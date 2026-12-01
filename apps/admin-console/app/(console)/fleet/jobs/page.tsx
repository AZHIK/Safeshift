import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref, periodRange } from '@/lib/fleet';
import { formatDate, formatMoney, shortId } from '@/lib/format';

import { AutoRefresh } from '../auto-refresh';
import { FleetTabs } from '../fleet-tabs';

export const dynamic = 'force-dynamic';

type FleetJob = {
  job_id: string;
  status: string;
  created_at: string;
  completed_at: string | null;
  driver_id: string | null;
  driver_name: string | null;
  vehicle_registration: string | null;
  pickup_address: string | null;
  destination_address: string | null;
  amount: number | null;
  currency_code: string | null;
  payment_status: string | null;
  driver_lat: number | null;
  driver_lng: number | null;
  location_updated_at: string | null;
};

const SCOPES = [
  { value: 'active', label: 'In progress' },
  { value: 'completed', label: 'Completed' },
  { value: 'cancelled', label: 'Cancelled' },
  { value: 'all', label: 'All' },
] as const;

export default async function FleetJobsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const sp = await searchParams;
  const ctx = await fleetContext(sp);
  const scope = SCOPES.find((s) => s.value === sp.scope)?.value ?? 'active';
  const dated = scope !== 'active';
  const period = periodRange(
    typeof sp.from === 'string' ? sp.from : undefined,
    typeof sp.to === 'string' ? sp.to : undefined,
  );
  const { data, error } = await ctx.supabase.rpc('fleet_jobs', {
    p_fleet: ctx.fleetId,
    p_scope: scope,
    p_from: dated ? period.from : null,
    p_to: dated ? period.to : null,
    p_limit: 300,
  });
  const jobs = (data ?? []) as FleetJob[];
  const fromValue = typeof sp.from === 'string' ? sp.from : period.label.slice(0, 10);
  const toValue = typeof sp.to === 'string' ? sp.to : period.label.slice(-10);

  return (
    <>
      <PageHeader
        title="Jobs"
        description="Jobs your drivers do while they are in your fleet. Jobs in progress refresh every 30 seconds."
      />
      <FleetTabs current="/fleet/jobs" fleetId={ctx.fleetId} owned={ctx.owned} query={ctx.query} />
      {scope === 'active' ? <AutoRefresh seconds={30} /> : null}
      <div className="inline" style={{ gap: 6, marginBottom: 12, flexWrap: 'wrap' }}>
        {SCOPES.map((s) => (
          <Link
            aria-current={s.value === scope ? 'page' : undefined}
            className={`btn btn-sm${s.value === scope ? ' btn-primary' : ''}`}
            href={fleetHref('/fleet/jobs', ctx.query, { scope: s.value })}
            key={s.value}
          >
            {s.label}
          </Link>
        ))}
      </div>
      {dated ? (
        <form className="card card-pad form-row" method="get" style={{ marginBottom: 12 }}>
          {ctx.query ? (
            <input name="fleet" type="hidden" value={ctx.query.replace('?fleet=', '')} />
          ) : null}
          <input name="scope" type="hidden" value={scope} />
          <label className="field">
            From
            <input className="input" defaultValue={fromValue} name="from" type="date" />
          </label>
          <label className="field">
            To
            <input className="input" defaultValue={toValue} name="to" type="date" />
          </label>
          <button className="btn btn-primary" type="submit">
            Show
          </button>
        </form>
      ) : null}
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <div className="card">
        <DataTable
          columns={[
            'Job',
            'Status',
            'Driver',
            'Route',
            'Fare',
            scope === 'active' ? 'Driver location' : 'Completed',
          ]}
          empty={scope === 'active' ? 'No jobs in progress right now.' : 'No jobs in this period.'}
          rows={jobs.map((job) => [
            <div key="j">
              <span className="mono">{shortId(job.job_id)}</span>
              <div className="small muted">{formatDate(job.created_at)}</div>
            </div>,
            <StatusBadge key="s" value={job.status} />,
            <div key="d">
              {job.driver_id ? (
                <Link href={fleetHref(`/fleet/drivers/${job.driver_id}`, ctx.query)}>
                  {job.driver_name ?? 'Driver'}
                </Link>
              ) : (
                '—'
              )}
              <div className="small muted mono">{job.vehicle_registration ?? ''}</div>
            </div>,
            <div className="small" key="r" style={{ maxWidth: 320 }}>
              <div>From: {job.pickup_address ?? '—'}</div>
              <div>To: {job.destination_address ?? '—'}</div>
            </div>,
            <div key="f">
              {job.amount != null ? formatMoney(job.amount, job.currency_code ?? 'TZS') : '—'}
              {job.payment_status ? (
                <div className="small muted">{job.payment_status.replaceAll('_', ' ')}</div>
              ) : null}
            </div>,
            scope === 'active' ? (
              job.driver_lat != null && job.driver_lng != null ? (
                <div key="l">
                  <a
                    href={`https://www.google.com/maps?q=${job.driver_lat},${job.driver_lng}`}
                    rel="noreferrer"
                    target="_blank"
                  >
                    Open map
                  </a>
                  <div className="small muted">{formatDate(job.location_updated_at)}</div>
                </div>
              ) : (
                <span className="small muted" key="l">
                  Not shared yet
                </span>
              )
            ) : (
              <span className="small muted" key="c">
                {formatDate(job.completed_at)}
              </span>
            ),
          ])}
        />
      </div>
    </>
  );
}
