import { friendlyError } from '@/lib/errors';
import { MetricCard } from '@/components/metric-card';
import { PageHeader } from '@/components/page-header';
import { requireArea } from '@/lib/guard';
import { formatDate, formatMoney } from '@/lib/format';
import { createClient } from '@/lib/supabase/server';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

export default async function AnalyticsPage() {
  await requireArea('analytics');
  const supabase = await createClient();
  const [{ data: live }, { data, error }] = await Promise.all([
    supabase.from('admin_dashboard_metrics').select('*').maybeSingle(),
    supabase
      .from('daily_metrics')
      .select(
        'id, metric_date, jobs_created, jobs_completed, jobs_cancelled, gross_booking_value, net_revenue, active_customers, active_drivers, new_customers, new_drivers, avg_acceptance_rate, avg_completion_minutes, avg_cancellation_rate, avg_rating, currency_code',
      )
      .order('metric_date', { ascending: false })
      .limit(30),
  ]);

  const rows = [...(data ?? [])].reverse();
  const totals = rows.reduce(
    (acc, row) => ({
      jobs: acc.jobs + Number(row.jobs_created ?? 0),
      completed: acc.completed + Number(row.jobs_completed ?? 0),
      cancelled: acc.cancelled + Number(row.jobs_cancelled ?? 0),
      gbv: acc.gbv + Number(row.gross_booking_value ?? 0),
      net: acc.net + Number(row.net_revenue ?? 0),
    }),
    { jobs: 0, completed: 0, cancelled: 0, gbv: 0, net: 0 },
  );
  const maxJobs = Math.max(1, ...rows.map((row) => Number(row.jobs_created ?? 0)));
  const currency = rows[0]?.currency_code ?? 'TZS';

  return (
    <>
      <PageHeader
        records={['analytics']}
        title="Reports"
        description="Marketplace totals: right now, this week, and each of the last 30 recorded days."
      />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <h2 className="section-title">Right now and this week</h2>
      <div className="grid grid-4" style={{ marginBottom: 16 }}>
        <MetricCard label="Jobs in progress" value={live?.active_jobs ?? 0} />
        <MetricCard label="Jobs in the last 24 hours" value={live?.jobs_last_24h ?? 0} />
        <MetricCard
          label="Total booking value in the last 7 days"
          value={formatMoney(live?.gbv_last_7d)}
        />
        <MetricCard label="Verified drivers" value={live?.verified_drivers ?? 0} />
        <MetricCard label="Active users" value={live?.active_users ?? 0} />
        <MetricCard label="Open disputes" value={live?.open_disputes ?? 0} />
      </div>
      <h2 className="section-title">Last 30 recorded days</h2>
      <div className="grid grid-4" style={{ marginBottom: 16 }}>
        <MetricCard label="Jobs created" value={totals.jobs} note="Last 30 recorded days" />
        <MetricCard
          label="Completed"
          value={totals.completed}
          note={`${totals.jobs ? Math.round((totals.completed / totals.jobs) * 100) : 0}% completion`}
        />
        <MetricCard label="Total booking value" value={formatMoney(totals.gbv, currency)} />
        <MetricCard label="Net revenue" value={formatMoney(totals.net, currency)} />
      </div>
      <div className="card card-pad" style={{ marginBottom: 16 }}>
        <h2 className="card-title">Daily job volume</h2>
        <p className="card-sub">Bars scale to the busiest day in this window.</p>
        <div style={{ display: 'flex', alignItems: 'end', gap: 5, height: 130, marginTop: 16 }}>
          {rows.map((row) => (
            <div
              key={row.metric_date}
              title={`${row.metric_date}: ${row.jobs_created} jobs`}
              style={{
                flex: 1,
                height: `${Math.max(4, (Number(row.jobs_created ?? 0) / maxJobs) * 100)}%`,
                background: 'linear-gradient(180deg, #2f8cff, #0b63d6)',
                borderRadius: '5px 5px 2px 2px',
              }}
            />
          ))}
          {rows.length === 0 ? <span className="muted">No daily metrics recorded yet.</span> : null}
        </div>
      </div>
      <div className="card">
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                {[
                  'Date',
                  'Created',
                  'Completed',
                  'Cancelled',
                  'Booking value',
                  'Net',
                  'Customers',
                  'Drivers',
                  'New users',
                  'Acceptance',
                  'Avg mins',
                  'Rating',
                ].map((column) => (
                  <th key={column}>{column}</th>
                ))}
                <th className="col-actions" aria-label="Actions" />
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr key={row.metric_date}>
                  <td className="small nowrap">{formatDate(row.metric_date)}</td>
                  <td>{row.jobs_created}</td>
                  <td>{row.jobs_completed}</td>
                  <td>{row.jobs_cancelled}</td>
                  <td className="small">
                    {formatMoney(row.gross_booking_value, row.currency_code ?? currency)}
                  </td>
                  <td className="small">
                    {formatMoney(row.net_revenue, row.currency_code ?? currency)}
                  </td>
                  <td>{row.active_customers}</td>
                  <td>{row.active_drivers}</td>
                  <td className="small">
                    +{row.new_customers} / +{row.new_drivers}
                  </td>
                  <td className="small">
                    {row.avg_acceptance_rate == null
                      ? '—'
                      : `${Math.round(Number(row.avg_acceptance_rate) * 100)}%`}
                  </td>
                  <td className="small">{row.avg_completion_minutes ?? '—'}</td>
                  <td className="small">
                    {row.avg_rating == null ? '—' : Number(row.avg_rating).toFixed(2)}
                  </td>
                  <td className="col-actions">
                    <RecordActions
                      table="daily_metrics"
                      id={row.id}
                      label={`Actions for ${row.metric_date}`}
                    />
                  </td>
                </tr>
              ))}
              {rows.length === 0 ? (
                <tr>
                  <td colSpan={13} className="table-empty">
                    No daily metrics recorded yet.
                  </td>
                </tr>
              ) : null}
            </tbody>
          </table>
        </div>
      </div>
    </>
  );
}
