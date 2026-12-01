import { DataTable } from '@/components/data-table';
import { MetricCard } from '@/components/metric-card';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref, periodRange } from '@/lib/fleet';
import { formatDate, formatMoney } from '@/lib/format';

import { FleetTabs } from '../fleet-tabs';

export const dynamic = 'force-dynamic';

type Earnings = {
  totals: {
    jobs: number;
    gross: number;
    commission: number;
    withholding: number;
    net: number;
    paid: number;
    currency: string | null;
  };
  drivers: {
    driver_id: string;
    name: string | null;
    jobs: number;
    gross: number;
    commission: number;
    net: number;
  }[];
  payouts: {
    id: string;
    driver_name: string | null;
    period_start: string;
    period_end: string;
    net_amount: number;
    currency_code: string;
    status: string;
    completed_at: string | null;
    provider_reference: string | null;
  }[];
};

/** What the fleet earned in a period, per driver, and what SafeShift has paid out. */
export default async function FleetEarningsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const sp = await searchParams;
  const ctx = await fleetContext(sp);
  const fromParam = typeof sp.from === 'string' ? sp.from : undefined;
  const toParam = typeof sp.to === 'string' ? sp.to : undefined;
  const period = periodRange(fromParam, toParam);
  const { data, error } = await ctx.supabase.rpc('fleet_earnings', {
    p_fleet: ctx.fleetId,
    p_from: period.from,
    p_to: period.to,
  });
  const earnings = data as Earnings | null;
  const currency = earnings?.totals.currency ?? 'TZS';
  const [fromValue, toValue] = period.label.split(' to ');
  const money = (value: number) => formatMoney(value, currency);

  return (
    <>
      <PageHeader
        title="Earnings"
        description="Your drivers’ earnings on fleet jobs are paid to your fleet’s payout account after SafeShift’s commission. Pay your drivers from there."
        actions={
          <a
            className="btn"
            href={fleetHref('/fleet/earnings/export', ctx.query, { from: fromValue, to: toValue })}
          >
            Download statement (CSV)
          </a>
        }
      />
      <FleetTabs
        current="/fleet/earnings"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      <form className="card card-pad form-row" method="get" style={{ marginBottom: 16 }}>
        {ctx.query ? (
          <input name="fleet" type="hidden" value={ctx.query.replace('?fleet=', '')} />
        ) : null}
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
      {error || !earnings ? (
        <div className="notice notice-error">
          {friendlyError(error?.message ?? 'Earnings could not be loaded.')}
        </div>
      ) : (
        <div className="section-stack">
          <div className="grid grid-4">
            <MetricCard
              label="Fares"
              value={money(earnings.totals.gross)}
              note={`${earnings.totals.jobs} completed job${earnings.totals.jobs === 1 ? '' : 's'}`}
            />
            <MetricCard label="SafeShift commission" value={money(earnings.totals.commission)} />
            <MetricCard
              label="Earned by the fleet"
              value={money(earnings.totals.net)}
              note={
                earnings.totals.withholding > 0
                  ? `After ${money(earnings.totals.withholding)} withholding tax`
                  : 'After commission'
              }
            />
            <MetricCard
              label="Paid out"
              value={money(earnings.totals.paid)}
              note={`${money(earnings.totals.net - earnings.totals.paid)} still to be paid`}
            />
          </div>

          <div className="card">
            <div className="card-pad" style={{ paddingBottom: 0 }}>
              <h2 className="card-title">By driver</h2>
            </div>
            <DataTable
              columns={['Driver', 'Jobs', 'Fares', 'Commission', 'Earned']}
              empty="No completed fleet jobs in this period."
              rows={earnings.drivers.map((d) => [
                d.name ?? 'Driver',
                d.jobs,
                money(d.gross),
                money(d.commission),
                <strong key="n">{money(d.net)}</strong>,
              ])}
            />
          </div>

          <div className="card">
            <div className="card-pad" style={{ paddingBottom: 0 }}>
              <h2 className="card-title">Payouts to your fleet</h2>
              <p className="card-sub">
                SafeShift pays each period’s earnings to your payout account, one transfer per
                driver.
              </p>
            </div>
            <DataTable
              columns={['Period', 'Driver', 'Amount', 'Status', 'Paid', 'Reference']}
              empty="No payouts in this period yet."
              rows={earnings.payouts.map((p) => [
                // The period end is exclusive: show its last day.
                `${p.period_start.slice(0, 10)} – ${new Date(Date.parse(p.period_end) - 1).toISOString().slice(0, 10)}`,
                p.driver_name ?? 'Driver',
                formatMoney(p.net_amount, p.currency_code),
                <StatusBadge key="s" value={p.status} />,
                formatDate(p.completed_at),
                <span className="mono small" key="r">
                  {p.provider_reference ?? '—'}
                </span>,
              ])}
            />
          </div>
        </div>
      )}
    </>
  );
}
