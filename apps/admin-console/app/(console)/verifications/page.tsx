import { friendlyError } from '@/lib/errors';
import { ListLimitNote } from '@/components/list-limit-note';
import Link from 'next/link';

import { approveVerificationAction, rejectVerificationAction } from '@/app/actions/admin';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { requireArea } from '@/lib/guard';
import { formatDate, shortId, titleize } from '@/lib/format';
import { recordHref } from '@/lib/data-records';
import { loadProfileSummaries } from '@/lib/profile-summaries';
import { createClient } from '@/lib/supabase/server';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

export default async function VerificationsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('verifications');
  const params = await searchParams;
  const status = typeof params.status === 'string' ? params.status : 'pending';
  const supabase = await createClient();
  let query = supabase
    .from('verification_requests')
    .select(
      'id, request_type, status, priority, submitted_at, decision_notes, driver_id, vehicle_id, business_account_id, vehicles(registration_number), business_accounts(legal_name, registration_number)',
    )
    .order('submitted_at', { ascending: true })
    .limit(100);
  if (status !== 'all') query = query.eq('status', status);
  const { data, error } = await query;
  const drivers = await loadProfileSummaries(
    supabase,
    (data ?? []).map((request) => request.driver_id),
  );
  const driverName = (id: string | null) => {
    const person = id ? drivers.get(id) : undefined;
    return person?.full_name ?? person?.display_name ?? shortId(id);
  };

  // What each open request still lacks (migration 0192): SafeShift cannot
  // approve a driver or vehicle until every required document is on file.
  const open = (data ?? []).filter(
    (r) => ['pending', 'in_review'].includes(r.status) && (r.driver_id || r.vehicle_id),
  );
  const missing = new Map(
    await Promise.all(
      open.map(async (r) => {
        const { data: names } = await supabase.rpc('verification_missing_documents', {
          p_request: r.id,
        });
        return [r.id, (names ?? []) as string[]] as const;
      }),
    ),
  );

  const rows = (data ?? []).map((request) => {
    const vehicle = request.vehicles as { registration_number?: string } | null;
    const business = request.business_accounts as {
      legal_name?: string;
      registration_number?: string;
    } | null;
    const subject =
      request.request_type === 'business_verification' ? (
        (business?.legal_name ?? shortId(request.business_account_id))
      ) : request.request_type === 'vehicle_verification' ? (
        <Link href={`/verifications/vehicles/${request.vehicle_id}`}>
          {vehicle?.registration_number ?? shortId(request.vehicle_id)}
        </Link>
      ) : request.driver_id ? (
        <Link href={`/drivers/${request.driver_id}#documents`}>
          {driverName(request.driver_id)}
        </Link>
      ) : (
        shortId(request.driver_id)
      );
    return [
      <div key="r">
        <strong>{titleize(request.request_type)}</strong>
        <div className="small muted mono">{shortId(request.id)}</div>
      </div>,
      <div key="s">
        {subject}
        {business?.registration_number ? (
          <div className="small muted">{business.registration_number}</div>
        ) : null}
      </div>,
      <div key="b">
        <StatusBadge value={request.status} />
        {missing.get(request.id)?.length ? (
          <div className="small" style={{ color: 'var(--red)' }}>
            Missing: {missing.get(request.id)!.join(', ')}
          </div>
        ) : null}
      </div>,
      <StatusBadge key="p" value={request.priority} />,
      <span className="small muted" key="d">
        {formatDate(request.submitted_at)}
      </span>,
      request.driver_id && ['pending', 'in_review'].includes(request.status) ? (
        // The decision is made beside the documents, never from the list.
        <Link
          className="btn btn-sm btn-primary"
          href={`/drivers/${request.driver_id}#documents`}
          key="go"
        >
          Review documents
        </Link>
      ) : request.vehicle_id && ['pending', 'in_review'].includes(request.status) ? (
        <Link
          className="btn btn-sm btn-primary"
          href={`/verifications/vehicles/${request.vehicle_id}#documents`}
          key="go"
        >
          Review documents
        </Link>
      ) : request.vehicle_id ? (
        <Link
          className="btn btn-sm"
          href={`/verifications/vehicles/${request.vehicle_id}`}
          key="go"
        >
          Open vehicle
        </Link>
      ) : (
        <span key="go" />
      ),
    ];
  });

  return (
    <>
      <PageHeader
        records={['verifications']}
        title="Document checks"
        description="Driver identity, vehicle papers and business registrations waiting for a decision. Oldest first. Open a driver to see their documents before you decide."
        actions={
          <>
            <Link className="btn" href="/verifications?status=pending">
              Pending
            </Link>
            <Link className="btn" href="/verifications?status=in_review">
              In review
            </Link>
            <Link className="btn" href="/verifications?status=all">
              All
            </Link>
          </>
        }
      />
      <Notice searchParams={params} />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <ListLimitNote
        count={(data ?? []).length}
        limit={100}
        noun="requests"
        records="verifications"
      />
      <div className="card">
        <DataTable
          columns={['Request', 'Subject', 'Status', 'Priority', 'Submitted', '']}
          rows={rows}
          actions={(data ?? []).map((request) => (
            <RecordActions
              key={request.id}
              table="verification_requests"
              id={request.id}
              generic="view"
              items={[
                ...(['pending', 'in_review'].includes(request.status) && !request.driver_id
                  ? [
                      {
                        kind: 'form' as const,
                        label: 'Approve request',
                        action: approveVerificationAction,
                        fields: { request_id: request.id },
                        confirm:
                          'Approve this verification? The driver, vehicle or business becomes verified.',
                      },
                      {
                        kind: 'form' as const,
                        label: 'Reject request',
                        action: rejectVerificationAction,
                        fields: { request_id: request.id },
                        reason:
                          'Why are you rejecting this request? The applicant will see your answer.',
                        danger: true,
                      },
                    ]
                  : []),
                ...(request.driver_id
                  ? [
                      {
                        kind: 'link' as const,
                        label: 'Review documents',
                        href: `/drivers/${request.driver_id}#documents`,
                      },
                    ]
                  : []),
                ...(request.vehicle_id
                  ? [
                      {
                        kind: 'link' as const,
                        label: 'Open vehicle',
                        href: recordHref('vehicles', request.vehicle_id),
                      },
                    ]
                  : []),
              ]}
            />
          ))}
          empty="No verification requests in this view."
        />
      </div>
    </>
  );
}
