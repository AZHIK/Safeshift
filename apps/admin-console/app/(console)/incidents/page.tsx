import { friendlyError } from '@/lib/errors';
import Link from 'next/link';
import { resolveIncidentAction } from '@/app/actions/admin';
import { AlertActions } from '@/components/alert-actions';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import {
  alertStatusLabel,
  alertTypeLabel,
  SOS_TYPES,
  sortAlerts,
  type AlertRow,
} from '@/lib/alerts';
import { hasPermission } from '@/lib/configuration/guard';
import { requireArea } from '@/lib/guard';
import { loadProfileSummaries } from '@/lib/profile-summaries';
import { formatDate, shortId, titleize } from '@/lib/format';
import { createClient } from '@/lib/supabase/server';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

export default async function IncidentsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const session = await requireArea('incidents');
  const params = await searchParams;
  const supabase = await createClient();
  const canChange = await hasPermission('manage_incidents');

  // Filters match the links on Home: ?status=open (new), ?status=active (new
  // or seen), ?type=sos (SOS and emergency reports, not routine checks).
  const statusFilter = typeof params.status === 'string' ? params.status : 'all';
  const typeFilter = params.type === 'sos' ? 'sos' : 'all';
  let alertQuery = supabase
    .from('trip_alerts')
    .select(
      'id, job_id, profile_id, alert_type, status, details, acknowledged_by, acknowledged_at, resolved_at, created_at',
    )
    .order('created_at', { ascending: false })
    .limit(200);
  if (statusFilter === 'open') alertQuery = alertQuery.eq('status', 'open');
  if (statusFilter === 'active') alertQuery = alertQuery.in('status', ['open', 'acknowledged']);
  if (typeFilter === 'sos') alertQuery = alertQuery.in('alert_type', [...SOS_TYPES]);
  const here = `/incidents${
    statusFilter !== 'all' || typeFilter !== 'all'
      ? `?${new URLSearchParams({
          ...(statusFilter !== 'all' ? { status: statusFilter } : {}),
          ...(typeFilter !== 'all' ? { type: typeFilter } : {}),
        }).toString()}`
      : ''
  }`;
  const [{ data: alerts, error: alertError }, { data: incidents, error: incidentError }] =
    await Promise.all([
      alertQuery,
      supabase
        .from('incidents')
        .select(
          'id, job_id, reported_by, incident_type, severity, status, description, occurred_at, resolved_at, resolution_summary',
        )
        .order('occurred_at', { ascending: false })
        .limit(50),
    ]);

  // New emergencies first, so none is pushed out of view by routine checks.
  const sortedAlerts = sortAlerts((alerts ?? []) as AlertRow[]);
  const people = await loadProfileSummaries(
    supabase,
    sortedAlerts.flatMap((alert) => [alert.profile_id, alert.acknowledged_by]),
  );
  const name = (id: string | null | undefined, fallback: string) => {
    if (!id) return fallback;
    if (id === session.userId) return 'you';
    const person = people.get(id);
    return person?.full_name ?? person?.display_name ?? `Person ${shortId(id)}`;
  };
  const filters = [
    {
      label: 'Active',
      href: '/incidents?status=active',
      on: statusFilter === 'active' && typeFilter === 'all',
    },
    {
      label: 'New SOS',
      href: '/incidents?status=open&type=sos',
      on: statusFilter === 'open' && typeFilter === 'sos',
    },
    { label: 'All alerts', href: '/incidents', on: statusFilter === 'all' && typeFilter === 'all' },
  ];

  return (
    <>
      <PageHeader
        records={['incidents', 'alerts']}
        title="Safety alerts"
        description="SOS alerts from trips, and formally reported incidents. Marking an alert as seen tells colleagues you are on it; it stays active until it is resolved."
      />
      <Notice searchParams={params} />
      {alertError ? (
        <div className="notice notice-error" role="alert">
          We could not load the alerts ({friendlyError(alertError.message)}).{' '}
          <Link className="btn btn-sm" href={here}>
            Try again
          </Link>
        </div>
      ) : null}
      {incidentError ? (
        <div className="notice notice-error">{friendlyError(incidentError.message)}</div>
      ) : null}
      <div className="section-stack">
        <div className="card">
          <div className="card-pad" style={{ paddingBottom: 0 }}>
            <h2 className="card-title">SOS and trip alerts</h2>
            <p className="card-sub">
              New emergencies first, then seen alerts that are still active.
            </p>
            <nav aria-label="Filter alerts" className="tools-groups" style={{ marginTop: 10 }}>
              {filters.map((filter) => (
                <Link
                  aria-current={filter.on ? 'page' : undefined}
                  className="filter-chip"
                  href={filter.href}
                  key={filter.href}
                >
                  {filter.label}
                </Link>
              ))}
            </nav>
          </div>
          {alertError ? null : (
            <DataTable
              columns={['Alert', 'From', 'Job', 'Report', 'Raised', 'Status']}
              rowIds={sortedAlerts.map((alert) => `alert-${alert.id}`)}
              rows={sortedAlerts.map((alert) => [
                <strong key="t">{alertTypeLabel(alert.alert_type)}</strong>,
                <span className="small" key="p">
                  {name(alert.profile_id, '—')}
                </span>,
                alert.job_id ? (
                  <Link className="mono small" href={`/jobs/${alert.job_id}`} key="j">
                    {shortId(alert.job_id)}
                  </Link>
                ) : (
                  <span key="j">—</span>
                ),
                <span className="small" key="d">
                  {alert.details ?? '—'}
                </span>,
                <span className="small muted nowrap" key="c">
                  {formatDate(alert.created_at)}
                </span>,
                <div key="s">
                  <StatusBadge label={alertStatusLabel(alert.status)} value={alert.status} />
                  {alert.acknowledged_by && alert.status !== 'open' ? (
                    <div className="small muted">
                      Seen by {name(alert.acknowledged_by, 'a colleague')}
                      {alert.acknowledged_at ? ` · ${formatDate(alert.acknowledged_at)}` : ''}
                    </div>
                  ) : null}
                </div>,
              ])}
              actions={sortedAlerts.map((alert) => (
                <div className="row-actions" key={alert.id}>
                  {canChange ? <AlertActions alert={alert} compact returnTo={here} /> : null}
                  <RecordActions
                    generic="view"
                    id={alert.id}
                    label={`More actions for this ${alertTypeLabel(alert.alert_type)} alert`}
                    table="trip_alerts"
                    viewHref={alert.job_id ? `/jobs/${alert.job_id}` : undefined}
                    items={
                      alert.profile_id
                        ? [
                            {
                              kind: 'link' as const,
                              label: 'Open person',
                              href: `/users/${alert.profile_id}`,
                            },
                          ]
                        : []
                    }
                  />
                </div>
              ))}
              empty={statusFilter === 'all' ? 'No SOS or trip alerts.' : 'No open safety alerts.'}
            />
          )}
        </div>
        <div className="card">
          <div className="card-pad" style={{ paddingBottom: 0 }}>
            <h2 className="card-title">Reported incidents</h2>
            <p className="card-sub">
              Accidents, theft, harassment, damage, medical, security, and other safety events.
            </p>
          </div>
          <DataTable
            columns={['Incident', 'Job', 'Type', 'Severity', 'Status', 'Description', 'Occurred']}
            rows={(incidents ?? []).map((incident) => [
              <span className="mono" key="i">
                <Link href={'/incidents/' + incident.id}>{shortId(incident.id)}</Link>
              </span>,
              <span className="mono small" key="j">
                {shortId(incident.job_id)}
              </span>,
              titleize(incident.incident_type),
              <StatusBadge key="v" value={incident.severity} />,
              <StatusBadge key="s" value={incident.status} />,
              <span className="small" key="d" style={{ maxWidth: 280 }}>
                {incident.description}
              </span>,
              <span className="small muted" key="o">
                {formatDate(incident.occurred_at)}
              </span>,
            ])}
            actions={(incidents ?? []).map((incident) => (
              <RecordActions
                generic="view"
                key={incident.id}
                table="incidents"
                id={incident.id}
                viewHref={`/incidents/${incident.id}`}
                items={[
                  ...(incident.job_id
                    ? [
                        {
                          kind: 'link' as const,
                          label: 'Open job',
                          href: `/jobs/${incident.job_id}`,
                        },
                      ]
                    : []),
                  ...['open', 'investigating', 'resolved', 'closed']
                    .filter((status) => status !== incident.status)
                    .map((status) => ({
                      kind: 'form' as const,
                      label: `Mark ${status}`,
                      action: resolveIncidentAction,
                      fields: { incident_id: incident.id, status },
                    })),
                ]}
              />
            ))}
            empty="No reported incidents."
          />
        </div>
      </div>
    </>
  );
}
