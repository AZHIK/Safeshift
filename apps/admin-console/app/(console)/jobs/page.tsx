import { ListLimitNote } from '@/components/list-limit-note';
import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { requireArea } from '@/lib/guard';
import { formatDate, formatMoney, shortId, titleize } from '@/lib/format';
import { loadEntityNames } from '@/lib/record-labels';
import { createClient } from '@/lib/supabase/server';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

export default async function JobsPage({
  searchParams,
}: {
  searchParams: Promise<{ status?: string }>;
}) {
  await requireArea('jobs');
  const params = await searchParams;
  const status = params.status ?? '';
  const supabase = await createClient();
  let query = supabase
    .from('jobs')
    .select(
      'id, status, created_at, completed_at, final_amount, final_currency_code, customer_id, driver_id',
    )
    .order('created_at', { ascending: false })
    .limit(100);
  if (status) query = query.eq('status', status);
  const { data, error } = await query;
  const names = await loadEntityNames({
    profiles: (data ?? []).flatMap((job) => [job.customer_id, job.driver_id]),
  });
  const person = (id: string | null) => (id ? (names.profiles?.[id] ?? shortId(id)) : '—');

  return (
    <>
      <PageHeader
        records={['jobs']}
        title="Jobs"
        description="Marketplace jobs across all stages. Use status filters to focus operations."
        actions={
          <Link className="btn btn-primary" href="/jobs/stuck">
            Stuck jobs
          </Link>
        }
      />
      <form className="card card-pad form-row" method="get" style={{ marginBottom: 16 }}>
        <div className="field">
          <label htmlFor="status">Status</label>
          <select className="input" id="status" name="status" defaultValue={status}>
            <option value="">All statuses</option>
            {[
              'requested',
              'quoted',
              'matched',
              'accepted',
              'heading_to_pickup',
              'arrived',
              'cargo_verified',
              'loading',
              'in_transit',
              'arrived_destination',
              'delivered',
              'disputed',
              'completed',
              'cancelled',
            ].map((value) => (
              <option value={value} key={value}>
                {titleize(value)}
              </option>
            ))}
          </select>
        </div>
        <button className="btn btn-primary" type="submit">
          Filter
        </button>
      </form>
      {error ? <div className="notice notice-error">Could not load jobs. Try again.</div> : null}
      <ListLimitNote count={(data ?? []).length} limit={100} noun="jobs" records="jobs" />
      <div className="card">
        <DataTable
          columns={['Job', 'Status', 'Customer', 'Driver', 'Fare', 'Created', 'Completed']}
          rows={(data ?? []).map((job) => [
            <Link className="mono" key="j" href={`/jobs/${job.id}`}>
              {shortId(job.id)}
            </Link>,
            <StatusBadge key="s" value={job.status} />,
            job.customer_id ? (
              <Link key="c" href={`/users/${job.customer_id}`}>
                {person(job.customer_id)}
              </Link>
            ) : (
              '—'
            ),
            job.driver_id ? (
              <Link key="d" href={`/drivers/${job.driver_id}`}>
                {person(job.driver_id)}
              </Link>
            ) : (
              <span className="small muted" key="d">
                Not assigned
              </span>
            ),
            formatMoney(job.final_amount, job.final_currency_code ?? 'TZS'),
            <span className="small muted" key="cr">
              {formatDate(job.created_at)}
            </span>,
            <span className="small muted" key="co">
              {formatDate(job.completed_at)}
            </span>,
          ])}
          actions={(data ?? []).map((job) => (
            <RecordActions
              key={job.id}
              table="jobs"
              id={job.id}
              viewHref={`/jobs/${job.id}`}
              items={[
                ...(job.customer_id
                  ? [
                      {
                        kind: 'link' as const,
                        label: 'Open customer',
                        href: `/users/${job.customer_id}`,
                      },
                    ]
                  : []),
                ...(job.driver_id
                  ? [
                      {
                        kind: 'link' as const,
                        label: 'Open driver',
                        href: `/drivers/${job.driver_id}`,
                      },
                    ]
                  : []),
              ]}
            />
          ))}
          empty="No jobs match this filter."
        />
      </div>
    </>
  );
}
