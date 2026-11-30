import { friendlyError } from '@/lib/errors';
import { ListLimitNote } from '@/components/list-limit-note';
import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { RecordActions } from '@/components/record-actions';
import { StatusBadge, statusLabel } from '@/components/status-badge';
import { formatDate, formatDeadline } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { loadProfileSummaries } from '@/lib/profile-summaries';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

const QUEUES = [
  { id: 'mine', label: 'My tickets' },
  { id: 'unassigned', label: 'Unassigned' },
  { id: 'overdue', label: 'Overdue' },
  { id: '', label: 'All tickets' },
] as const;
const STATUSES = ['open', 'in_progress', 'waiting_customer', 'resolved', 'closed'];

/** A ticket still waiting on staff whose reply-by time has passed. */
function isOverdue(due: string | null, status: string): boolean {
  return (
    Boolean(due) && Date.parse(String(due)) < Date.now() && ['open', 'in_progress'].includes(status)
  );
}

export default async function SupportPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const session = await requireArea('support');
  const params = await searchParams;
  const status =
    typeof params.status === 'string' && STATUSES.includes(params.status) ? params.status : '';
  const queue = typeof params.queue === 'string' ? params.queue : '';
  const supabase = await createClient();
  let query = supabase
    .from('support_tickets')
    .select(
      'id, ticket_number, subject, status, priority, sla_due_at, created_at, updated_at, opened_by, assigned_to, support_categories(name), support_ticket_messages(id)',
    )
    .order('created_at', { ascending: false })
    .limit(100);
  if (status) query = query.eq('status', status);
  if (queue === 'mine') query = query.eq('assigned_to', session.userId);
  if (queue === 'unassigned') query = query.is('assigned_to', null);
  if (queue === 'overdue') {
    query = query.lt('sla_due_at', new Date().toISOString()).in('status', ['open', 'in_progress']);
  }
  const { data, error } = await query;
  const customers = await loadProfileSummaries(
    supabase,
    (data ?? []).map((ticket) => ticket.opened_by),
  );
  const queueHref = (id: string) => {
    const qs = new URLSearchParams();
    if (id) qs.set('queue', id);
    if (status) qs.set('status', status);
    const text = qs.toString();
    return text ? `/support?${text}` : '/support';
  };

  return (
    <>
      <PageHeader
        records={['support']}
        title="Tickets"
        description="Account, payment, app, trip and verification questions from customers and drivers. Disputes are handled separately."
      />
      <Notice searchParams={params} />
      <div className="card">
        <div className="card-pad config-toolbar ticket-toolbar">
          <nav aria-label="Ticket queues" className="tools-groups">
            {QUEUES.map((entry) => (
              <Link
                aria-current={queue === entry.id ? 'page' : undefined}
                className="filter-chip"
                href={queueHref(entry.id)}
                key={entry.id || 'all'}
              >
                {entry.label}
              </Link>
            ))}
          </nav>
          <form className="inline" role="search">
            {queue ? <input name="queue" type="hidden" value={queue} /> : null}
            <label className="inline small" htmlFor="ticket-status">
              Filter
              <select className="input" defaultValue={status} id="ticket-status" name="status">
                <option value="">Any status</option>
                {STATUSES.map((value) => (
                  <option key={value} value={value}>
                    {statusLabel(value)}
                  </option>
                ))}
              </select>
            </label>
            <button className="btn" type="submit">
              Apply
            </button>
          </form>
        </div>
        {error ? (
          <div className="notice notice-error" role="alert" style={{ margin: 16 }}>
            We could not load the tickets ({friendlyError(error.message)}).{' '}
            <Link className="btn btn-sm" href={queueHref(queue)}>
              Try again
            </Link>
          </div>
        ) : (
          <>
            <ListLimitNote
              count={(data ?? []).length}
              limit={100}
              noun="tickets"
              records="support"
            />
            <DataTable
              columns={['Subject', 'From', 'Status', 'Priority', 'Reply by', 'Updated']}
              rows={(data ?? []).map((ticket) => {
                const category = ticket.support_categories as { name?: string } | null;
                const customer = customers.get(ticket.opened_by);
                const overdue = isOverdue(ticket.sla_due_at, ticket.status);
                return [
                  <div key="s">
                    <Link href={`/support/${ticket.id}`}>
                      <strong>{ticket.subject}</strong>
                    </Link>
                    <div className="small muted">
                      {ticket.ticket_number} · {category?.name ?? 'Support'} ·{' '}
                      {ticket.support_ticket_messages?.length ?? 0} messages
                    </div>
                  </div>,
                  <span className="small" key="f">
                    {customer?.full_name ?? customer?.display_name ?? customer?.phone ?? '—'}
                  </span>,
                  <StatusBadge key="st" value={ticket.status} />,
                  <StatusBadge key="p" value={ticket.priority} />,
                  <span className={`small${overdue ? ' text-danger' : ''}`} key="d">
                    {ticket.sla_due_at
                      ? `${overdue ? 'Overdue. ' : ''}${formatDeadline(ticket.sla_due_at)}`
                      : '—'}
                  </span>,
                  <span className="small muted" key="u">
                    {formatDate(ticket.updated_at)}
                  </span>,
                ];
              })}
              actions={(data ?? []).map((ticket) => (
                <div className="row-actions" key={ticket.id}>
                  <Link className="btn btn-sm" href={`/support/${ticket.id}#reply`}>
                    Open
                  </Link>
                  <RecordActions
                    generic="view"
                    id={ticket.id}
                    label={`More actions for ticket ${ticket.ticket_number}`}
                    table="support_tickets"
                    items={
                      ticket.opened_by
                        ? [
                            {
                              kind: 'link',
                              label: 'Open customer',
                              href: `/users/${ticket.opened_by}`,
                            },
                          ]
                        : []
                    }
                  />
                </div>
              ))}
              empty="No tickets match this filter."
            />
          </>
        )}
      </div>
    </>
  );
}
