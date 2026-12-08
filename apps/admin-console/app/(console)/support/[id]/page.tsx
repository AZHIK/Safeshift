import { friendlyError } from '@/lib/errors';
import { ReplyForm } from './reply-text';
import Link from 'next/link';
import { notFound } from 'next/navigation';

import { replyTicketAction, updateTicketAction } from '@/app/actions/admin';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge, statusLabel } from '@/components/status-badge';
import { requireArea } from '@/lib/guard';
import { formatDate, shortId, STAFF_TIME_ZONE_NAME, titleize, toStaffInput } from '@/lib/format';
import { loadProfileSummaries } from '@/lib/profile-summaries';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

export default async function SupportDetailPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('support');
  const { id } = await params;
  const query = await searchParams;
  const supabase = await createClient();
  const { data: ticket, error } = await supabase
    .from('support_tickets')
    .select('*, support_categories(name), support_ticket_messages(*)')
    .eq('id', id)
    .maybeSingle();
  if (!ticket && !error) notFound();

  const [agents, replies] = await Promise.all([
    supabase.rpc('admin_ticket_agents', { p_ticket_id: id }),
    supabase
      .from('support_saved_replies')
      .select('id,name,body')
      .eq('is_active', true)
      .order('name'),
  ]);
  const messages = [...(ticket?.support_ticket_messages ?? [])].sort(
    (a, b) => Number(a.id) - Number(b.id),
  );
  const category = ticket?.support_categories as { name?: string } | null;
  const people = await loadProfileSummaries(supabase, [
    ticket?.opened_by,
    ticket?.assigned_to,
    ...messages.map((message) => message.sender_profile_id),
  ]);
  const name = (personId: string | null | undefined, fallback: string) => {
    if (!personId) return fallback;
    const person = people.get(personId);
    return (
      person?.full_name ?? person?.display_name ?? person?.phone ?? `Person ${shortId(personId)}`
    );
  };

  return (
    <>
      <PageHeader
        title={ticket ? String(ticket.subject) : 'Ticket'}
        description={
          ticket
            ? `${ticket.ticket_number} · ${category?.name ?? 'Support'} · opened ${formatDate(ticket.created_at)}`
            : undefined
        }
        actions={
          <Link className="btn" href="/support">
            Back to tickets
          </Link>
        }
      />
      <Notice searchParams={query} />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      {!ticket ? (
        <div className="card table-empty">Ticket not found.</div>
      ) : (
        <div className="split">
          <div className="section-stack">
            <div className="card card-pad">
              <div className="inline" style={{ justifyContent: 'space-between', width: '100%' }}>
                <div>
                  <div className="small muted">From</div>
                  <Link href={`/users/${ticket.opened_by}`}>
                    {name(ticket.opened_by, 'Customer')}
                  </Link>
                </div>
                <div>
                  <div className="small muted">Assigned to</div>
                  <span>
                    {ticket.assigned_to ? name(ticket.assigned_to, 'Staff') : 'Unassigned'}
                  </span>
                </div>
                <StatusBadge value={ticket.status} />
                <StatusBadge value={ticket.priority} />
              </div>
              {ticket.related_job_id ? (
                <p className="small">
                  Related job:{' '}
                  <Link className="mono" href={`/jobs/${ticket.related_job_id}`}>
                    {shortId(ticket.related_job_id)}
                  </Link>
                </p>
              ) : null}
              {ticket.related_dispute_id ? (
                <p className="small">
                  Related dispute:{' '}
                  <span className="mono">{shortId(ticket.related_dispute_id)}</span>
                </p>
              ) : null}
            </div>
            <div className="card card-pad">
              <h2 className="card-title">Conversation</h2>
              <p className="card-sub">Staff notes are highlighted. Only staff can read them.</p>
              <div className="message-list" style={{ marginTop: 12 }}>
                {messages.length === 0 ? (
                  <div className="table-empty">No messages yet.</div>
                ) : (
                  messages.map((message) => (
                    <div
                      className={`message ${message.is_internal_note ? 'internal' : ''}`}
                      key={message.id}
                    >
                      <div className="message-meta">
                        {message.is_internal_note ? 'Staff note, only staff can read this · ' : ''}
                        {name(message.sender_profile_id, 'Unknown sender')} ·{' '}
                        {formatDate(message.created_at)}
                      </div>
                      {message.message}
                    </div>
                  ))
                )}
              </div>
            </div>
            <div className="card card-pad" id="reply" tabIndex={-1}>
              <h2 className="card-title">Write a message</h2>
              <ReplyForm
                action={replyTicketAction}
                choices={replies.data ?? []}
                sent={query.sent === '1'}
                ticketId={ticket.id}
              />
            </div>
          </div>
          <div className="card card-pad">
            <h2 className="card-title">Manage ticket</h2>
            <form action={updateTicketAction} className="form" style={{ marginTop: 10 }}>
              <input type="hidden" name="ticket_id" value={ticket.id} />
              <div className="field">
                <label>Status</label>
                <select className="input" name="status" defaultValue={ticket.status}>
                  {['open', 'in_progress', 'waiting_customer', 'resolved', 'closed'].map(
                    (value) => (
                      <option value={value} key={value}>
                        {statusLabel(value)}
                      </option>
                    ),
                  )}
                </select>
              </div>
              <div className="field">
                <label>Priority</label>
                <select className="input" name="priority" defaultValue={ticket.priority}>
                  {['low', 'normal', 'high', 'urgent'].map((value) => (
                    <option value={value} key={value}>
                      {titleize(value)}
                    </option>
                  ))}
                </select>
              </div>
              <label className="field">
                Assigned agent
                <select
                  name="assigned_to"
                  className="input"
                  defaultValue={ticket.assigned_to ?? ''}
                >
                  <option value="">Unassigned</option>
                  {ticket.assigned_to &&
                    !(agents.data ?? []).some(
                      (a: { id: string }) => a.id === ticket.assigned_to,
                    ) && <option value={ticket.assigned_to}>Current assignee</option>}
                  {(agents.data ?? []).map((agent: { id: string; name: string }) => (
                    <option value={agent.id} key={agent.id}>
                      {agent.name}
                    </option>
                  ))}
                </select>
              </label>
              <label className="field">
                Reply by ({STAFF_TIME_ZONE_NAME})
                <input
                  className="input"
                  defaultValue={toStaffInput(ticket.sla_due_at)}
                  name="sla_due_at"
                  type="datetime-local"
                />
              </label>
              <button className="btn" type="submit">
                Save ticket details
              </button>
            </form>
          </div>
        </div>
      )}
    </>
  );
}
