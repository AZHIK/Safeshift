import Link from 'next/link';
import { redirect } from 'next/navigation';
import type { ReactNode } from 'react';

import { redispatchJobAction } from '@/app/actions/jobs';
import { AlertActions } from '@/components/alert-actions';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { RealtimeDashboard } from '@/components/realtime-dashboard';
import { StatusBadge } from '@/components/status-badge';
import {
  alertStatusLabel,
  alertTypeLabel,
  isSos,
  SOS_TYPES,
  sortAlerts,
  type AlertRow,
} from '@/lib/alerts';
import { canSee } from '@/lib/areas';
import { getAdminSession } from '@/lib/auth';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { formatAgo, formatDeadline, formatMoney, shortId } from '@/lib/format';
import { loadProfileSummaries, type ProfileSummary } from '@/lib/profile-summaries';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

const SHOWN = 5;

type Section = {
  id: string;
  title: string;
  /** null while the list could not be loaded. */
  items: ReactNode[] | null;
  empty: string;
  failed: string;
  more?: { href: string; label: string };
};

type StuckJob = {
  job_id: string;
  issue: string;
  minutes_in_status: number;
  customer_name: string | null;
  suggested_action: 'redispatch' | 'release' | 'contact';
};

function personName(
  people: Map<string, ProfileSummary>,
  id: string | null | undefined,
  fallback = 'Unknown person',
) {
  if (!id) return fallback;
  const person = people.get(id);
  return person?.full_name ?? person?.display_name ?? person?.phone ?? `Person ${shortId(id)}`;
}

/**
 * Home: what needs this person's attention now, with the action beside it.
 *
 * Each list is shown only to staff whose role can open it, and each query is
 * also limited by row-level security. A list that fails to load says so with
 * a Try again link instead of looking empty.
 */
export default async function HomePage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const session = await getAdminSession();
  if (!session) return null;
  // A fleet owner's Home is their own fleet.
  if (session.role === 'fleet_owner') redirect('/fleets');

  const { permissions } = await getCallerPermissions();
  const may = (area: string) => canSee(permissions, area, session.role);
  const canChangeAlerts = permissions.has('manage_incidents');
  // job_request_dispatch accepts either permission.
  const canDispatch = permissions.has('assign_drivers') || permissions.has('manage_dispatch');
  const supabase = await createClient();
  const none = Promise.resolve(null);

  const [alerts, sosCount, checks, checkCount, tickets, unassigned, stuck, refunds] =
    await Promise.all([
      may('incidents')
        ? supabase
            .from('trip_alerts')
            .select(
              'id, alert_type, status, created_at, job_id, profile_id, details, acknowledged_by, acknowledged_at',
            )
            .in('status', ['open', 'acknowledged'])
            .order('created_at', { ascending: true })
            .limit(500)
        : none,
      may('incidents')
        ? supabase
            .from('trip_alerts')
            .select('id', { count: 'exact', head: true })
            .eq('status', 'open')
            .in('alert_type', [...SOS_TYPES])
        : none,
      may('verifications')
        ? supabase
            .from('verification_requests')
            .select('id, request_type, status, submitted_at, driver_id')
            .in('status', ['pending', 'in_review'])
            .not('driver_id', 'is', null)
            .order('submitted_at', { ascending: true })
            .limit(SHOWN)
        : none,
      may('verifications')
        ? supabase
            .from('verification_requests')
            .select('id', { count: 'exact', head: true })
            .in('status', ['pending', 'in_review'])
        : none,
      may('support')
        ? supabase
            .from('support_tickets')
            .select('id, ticket_number, subject, status, priority, sla_due_at, opened_by', {
              count: 'exact',
            })
            .eq('assigned_to', session.userId)
            .in('status', ['open', 'in_progress'])
            .order('sla_due_at', { ascending: true, nullsFirst: false })
            .limit(SHOWN)
        : none,
      may('support')
        ? supabase
            .from('support_tickets')
            .select('id', { count: 'exact', head: true })
            .is('assigned_to', null)
            .in('status', ['open', 'in_progress'])
        : none,
      may('jobs') ? supabase.rpc('admin_stuck_jobs', { p_limit: 50 }) : none,
      may('payments')
        ? supabase
            .from('refunds')
            .select('id, payment_id, amount, currency_code, reason, created_at', { count: 'exact' })
            .eq('status', 'processing')
            .order('created_at', { ascending: true })
            .limit(SHOWN)
        : none,
    ]);

  // Names for every person shown, in one lookup.
  const alertRows = sortAlerts((alerts?.data ?? []) as AlertRow[]);
  const shownAlerts = alertRows.slice(0, SHOWN);
  const refundRows = (refunds?.data ?? []) as {
    id: string;
    payment_id: string;
    amount: number;
    currency_code: string;
    reason: string;
    created_at: string;
  }[];
  const { data: refundPayments } = refundRows.length
    ? await supabase
        .from('payments')
        .select('id, customer_id')
        .in(
          'id',
          refundRows.map((r) => r.payment_id),
        )
    : { data: [] as { id: string; customer_id: string }[] };
  const customerOfPayment = new Map(
    (refundPayments ?? []).map((p) => [p.id, p.customer_id as string]),
  );
  const people = await loadProfileSummaries(supabase, [
    ...shownAlerts.flatMap((a) => [a.profile_id, a.acknowledged_by]),
    ...(checks?.data ?? []).map((c) => c.driver_id),
    ...(tickets?.data ?? []).map((t) => t.opened_by),
    ...[...customerOfPayment.values()],
  ]);

  const now = new Date();
  const sections: Section[] = [];

  if (alerts) {
    sections.push({
      id: 'alerts',
      title: 'Safety alerts',
      items: alerts.error
        ? null
        : shownAlerts.map((alert) => (
            <li
              className={`attention-item${alert.status === 'open' && isSos(alert) ? ' attention-urgent' : ''}`}
              id={`alert-${alert.id}`}
              key={alert.id}
            >
              <div className="attention-main">
                <div className="attention-title">
                  <StatusBadge value={alert.status} label={alertStatusLabel(alert.status)} />{' '}
                  <strong>{alertTypeLabel(alert.alert_type)}</strong> from{' '}
                  {personName(people, alert.profile_id)}
                </div>
                <div className="small muted">
                  {alert.job_id ? (
                    <>
                      Job{' '}
                      <Link className="mono" href={`/jobs/${alert.job_id}`}>
                        {shortId(alert.job_id)}
                      </Link>{' '}
                      ·{' '}
                    </>
                  ) : null}
                  {formatAgo(alert.created_at, now)}
                  {alert.status === 'acknowledged'
                    ? ` · Seen by ${alert.acknowledged_by === session.userId ? 'you' : personName(people, alert.acknowledged_by, 'a colleague')}`
                    : ''}
                </div>
                {alert.details ? <p className="attention-detail">{alert.details}</p> : null}
              </div>
              {canChangeAlerts ? (
                <AlertActions alert={alert} compact returnTo="/dashboard" />
              ) : null}
            </li>
          )),
      empty: 'No open safety alerts.',
      failed: 'We could not load the alerts.',
      more:
        alertRows.length > SHOWN
          ? { href: '/incidents?status=active', label: `See all ${alertRows.length} active alerts` }
          : { href: '/incidents', label: 'Open safety alerts' },
    });
  }

  if (tickets) {
    sections.push({
      id: 'tickets',
      title: 'Tickets waiting for your reply',
      items: tickets.error
        ? null
        : (tickets.data ?? []).map((ticket) => {
            const overdue = ticket.sla_due_at && Date.parse(ticket.sla_due_at) < now.getTime();
            return (
              <li className={`attention-item${overdue ? ' attention-urgent' : ''}`} key={ticket.id}>
                <div className="attention-main">
                  <div className="attention-title">
                    <Link href={`/support/${ticket.id}#reply`}>{ticket.subject}</Link>
                  </div>
                  <div className="small muted">
                    {personName(people, ticket.opened_by, 'Customer')} · {ticket.ticket_number} ·{' '}
                    {ticket.sla_due_at
                      ? `${overdue ? 'Overdue. ' : ''}Reply by ${formatDeadline(ticket.sla_due_at)}`
                      : 'No reply-by time'}
                  </div>
                </div>
                <Link className="btn btn-sm btn-primary" href={`/support/${ticket.id}#reply`}>
                  Reply
                </Link>
              </li>
            );
          }),
      empty: 'No tickets are waiting for your reply.',
      failed: 'We could not load your tickets.',
      more: {
        href: '/support?queue=unassigned',
        label: `Unassigned tickets (${unassigned?.count ?? 0})`,
      },
    });
  }

  if (checks) {
    sections.push({
      id: 'checks',
      title: 'Document checks',
      items: checks.error
        ? null
        : (checks.data ?? []).map((check) => (
            <li className="attention-item" key={check.id}>
              <div className="attention-main">
                <div className="attention-title">
                  <strong>{personName(people, check.driver_id, 'Driver')}</strong>
                </div>
                <div className="small muted">
                  {check.request_type === 'vehicle_verification'
                    ? 'Vehicle papers'
                    : 'Driver identity and licence'}{' '}
                  · waiting {formatAgo(check.submitted_at, now).replace(' ago', '')}
                </div>
              </div>
              <Link
                className="btn btn-sm btn-primary"
                href={`/drivers/${check.driver_id}#documents`}
              >
                Review documents
              </Link>
            </li>
          )),
      empty: 'No documents are waiting for a check.',
      failed: 'We could not load the document checks.',
      more: { href: '/verifications', label: `All document checks (${checkCount?.count ?? 0})` },
    });
  }

  if (stuck) {
    const rows = (stuck.data ?? []) as StuckJob[];
    sections.push({
      id: 'jobs',
      title: 'Jobs that need help',
      items: stuck.error
        ? null
        : rows.slice(0, SHOWN).map((job) => (
            <li className="attention-item" key={job.job_id}>
              <div className="attention-main">
                <div className="attention-title">
                  Job{' '}
                  <Link className="mono" href={`/jobs/${job.job_id}`}>
                    {shortId(job.job_id)}
                  </Link>
                  {job.customer_name ? ` for ${job.customer_name}` : ''}
                </div>
                <div className="small muted">{job.issue}</div>
              </div>
              {job.suggested_action === 'redispatch' && canDispatch ? (
                <form action={redispatchJobAction}>
                  <input type="hidden" name="job_id" value={job.job_id} />
                  <input type="hidden" name="return_to" value="/dashboard" />
                  <button className="btn btn-sm btn-primary" type="submit">
                    Search for a driver
                  </button>
                </form>
              ) : (
                <Link className="btn btn-sm" href={`/jobs/stuck#job-${job.job_id}`}>
                  See what to do
                </Link>
              )}
            </li>
          )),
      empty: 'No jobs need help right now.',
      failed: 'We could not load the jobs that need help.',
      more: { href: '/jobs/stuck', label: `All jobs that need help (${rows.length})` },
    });
  }

  if (refunds) {
    sections.push({
      id: 'refunds',
      title: 'Refunds waiting for payment',
      items: refunds.error
        ? null
        : refundRows.map((refund) => (
            <li className="attention-item" key={refund.id}>
              <div className="attention-main">
                <div className="attention-title">
                  <strong>{formatMoney(refund.amount, refund.currency_code)}</strong> to{' '}
                  {personName(people, customerOfPayment.get(refund.payment_id), 'the customer')}
                </div>
                <div className="small muted">
                  Waiting {formatAgo(refund.created_at, now).replace(' ago', '')} · {refund.reason}
                </div>
              </div>
              <Link
                className="btn btn-sm btn-primary"
                href={`/payments/${refund.payment_id}?refund=${refund.id}#refund-${refund.id}`}
              >
                Open refund
              </Link>
            </li>
          )),
      empty: 'No refunds are waiting for payment.',
      failed: 'We could not load the refunds.',
      more: { href: '/payments', label: `All payments` },
    });
  }

  // The counts link to the work they count. Open SOS counts only new SOS and
  // emergency reports, never routine safety checks.
  const counts: { label: string; value: number | null; href: string; urgent?: boolean }[] = [];
  if (sosCount) {
    counts.push({
      label: 'Open SOS',
      value: sosCount.error ? null : (sosCount.count ?? 0),
      href: '/incidents?status=open&type=sos',
      urgent: true,
    });
  }
  if (tickets)
    counts.push({
      label: 'My tickets',
      value: tickets.error ? null : (tickets.count ?? 0),
      href: '/support?queue=mine',
    });
  if (checkCount)
    counts.push({
      label: 'Document checks',
      value: checkCount.error ? null : (checkCount.count ?? 0),
      href: '/verifications',
    });
  if (stuck)
    counts.push({
      label: 'Jobs that need help',
      value: stuck.error ? null : ((stuck.data ?? []) as StuckJob[]).length,
      href: '/jobs/stuck',
    });
  if (refunds)
    counts.push({
      label: 'Refunds waiting',
      value: refunds.error ? null : (refunds.count ?? 0),
      href: '/payments#refunds-waiting',
    });

  return (
    <>
      <PageHeader
        title="Home"
        description="What needs your attention now."
        actions={<RealtimeDashboard />}
      />
      <Notice searchParams={params} />

      {counts.length > 0 ? (
        <ul className="count-links" aria-label="Summary">
          {counts.map((count) => (
            <li key={count.label}>
              <Link
                className={`count-link${count.urgent && count.value ? ' count-urgent' : ''}`}
                href={count.href}
              >
                <span className="count-value">{count.value ?? '?'}</span>
                <span className="count-label">{count.label}</span>
              </Link>
            </li>
          ))}
        </ul>
      ) : null}

      <section aria-labelledby="attention-title" className="card card-pad">
        <h2 className="card-title" id="attention-title">
          Needs attention
        </h2>
        {sections.length === 0 ? (
          <p className="card-sub">
            Nothing here needs your role. Use <Link href="/tools">All tools</Link> to open the pages
            you work on.
          </p>
        ) : (
          sections.map((section) => (
            <div className="attention-section" key={section.id}>
              <h3 className="attention-heading">{section.title}</h3>
              {section.items === null ? (
                <div className="notice notice-error attention-failed" role="alert">
                  {section.failed}{' '}
                  <Link className="btn btn-sm" href="/dashboard">
                    Try again
                  </Link>
                </div>
              ) : section.items.length === 0 ? (
                <p className="small muted">{section.empty}</p>
              ) : (
                <ul className="attention-list">{section.items}</ul>
              )}
              {section.more ? (
                <Link className="small attention-more" href={section.more.href}>
                  {section.more.label}
                </Link>
              ) : null}
            </div>
          ))
        )}
      </section>
    </>
  );
}
