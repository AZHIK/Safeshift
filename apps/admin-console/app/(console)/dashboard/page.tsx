import Link from 'next/link';
import { redirect } from 'next/navigation';

import { PageHeader } from '@/components/page-header';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { formatAgo, formatDate, formatMoney, shortId, titleize } from '@/lib/format';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

type DailyMetric = {
  metric_date: string;
  jobs_created: number;
  jobs_completed: number;
  gross_booking_value: number;
  net_revenue: number;
  active_customers: number;
  active_drivers: number;
  avg_acceptance_rate: number | null;
  avg_completion_minutes: number | null;
  avg_rating: number | null;
  currency_code: string;
};

type TrendPoint = { label: string; value: number };

function percent(value: number | null | undefined) {
  return value == null ? '—' : `${Math.round(Number(value) * 100)}%`;
}

function compactNumber(value: number | null | undefined) {
  return new Intl.NumberFormat('en', { notation: 'compact', maximumFractionDigits: 1 }).format(
    Number(value ?? 0),
  );
}

/** Builds a responsive SVG polyline from the last recorded daily values. */
function TrendChart({ points, color = '#2f8cff' }: { points: TrendPoint[]; color?: string }) {
  if (!points.length) {
    return (
      <div className="dashboard-chart-empty">
        Analytics will appear after the first daily metrics run.
      </div>
    );
  }

  const maximum = Math.max(...points.map((point) => point.value), 1);
  const coordinates = points
    .map((point, index) => {
      const x = points.length === 1 ? 50 : (index / (points.length - 1)) * 100;
      const y = 92 - (point.value / maximum) * 74;
      return `${x},${y}`;
    })
    .join(' ');
  const area = `0,100 ${coordinates} 100,100`;
  const fillId = `trend-fill-${color.slice(1)}`;

  return (
    <div className="dashboard-chart" role="img" aria-label="Fourteen-day trend chart">
      <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
        <defs>
          <linearGradient id={fillId} x1="0" x2="0" y1="0" y2="1">
            <stop offset="0" stopColor={color} stopOpacity="0.26" />
            <stop offset="1" stopColor={color} stopOpacity="0" />
          </linearGradient>
        </defs>
        <line x1="0" x2="100" y1="92" y2="92" className="dashboard-chart-grid" />
        <line x1="0" x2="100" y1="55" y2="55" className="dashboard-chart-grid" />
        <line x1="0" x2="100" y1="18" y2="18" className="dashboard-chart-grid" />
        <polygon fill={`url(#${fillId})`} points={area} />
        <polyline
          fill="none"
          points={coordinates}
          stroke={color}
          strokeWidth="2.6"
          vectorEffect="non-scaling-stroke"
        />
      </svg>
      <div className="dashboard-chart-labels">
        <span>{points[0].label}</span>
        <span>{points.at(-1)?.label}</span>
      </div>
    </div>
  );
}

function SummaryCard({
  label,
  value,
  note,
  tone = 'blue',
}: {
  label: string;
  value: string | number;
  note: string;
  tone?: 'blue' | 'green' | 'violet' | 'amber';
}) {
  return (
    <article className={`dashboard-summary dashboard-summary-${tone}`}>
      <span className="dashboard-summary-label">{label}</span>
      <strong>{value}</strong>
      <span className="dashboard-summary-note">{note}</span>
      <span className="dashboard-summary-orb" aria-hidden="true" />
    </article>
  );
}

/** Executive marketplace view: live counters, trends, and leadership actions. */
export default async function DashboardPage() {
  const caller = await getCallerPermissions();
  if (!caller.isSuperAdmin) {
    redirect(
      `/tools?error=${encodeURIComponent('The dashboard is available to super administrators only.')}`,
    );
  }

  const supabase = await createClient();
  const [
    { data: live, error: liveError },
    { data: daily, error: dailyError },
    pendingVerifications,
    unassignedTickets,
    refundsWaiting,
    recentJobs,
    recentTickets,
  ] = await Promise.all([
    supabase.from('admin_dashboard_metrics').select('*').maybeSingle(),
    supabase
      .from('daily_metrics')
      .select(
        'metric_date, jobs_created, jobs_completed, gross_booking_value, net_revenue, active_customers, active_drivers, avg_acceptance_rate, avg_completion_minutes, avg_rating, currency_code',
      )
      .order('metric_date', { ascending: false })
      .limit(14),
    supabase
      .from('verification_requests')
      .select('id', { count: 'exact', head: true })
      .in('status', ['pending', 'in_review']),
    supabase
      .from('support_tickets')
      .select('id', { count: 'exact', head: true })
      .is('assigned_to', null)
      .in('status', ['open', 'in_progress']),
    supabase
      .from('refunds')
      .select('id', { count: 'exact', head: true })
      .in('status', ['requested', 'processing']),
    supabase
      .from('jobs')
      .select('id, status, created_at, final_amount, final_currency_code')
      .order('created_at', { ascending: false })
      .limit(5),
    supabase
      .from('support_tickets')
      .select('id, subject, priority, created_at')
      .order('created_at', { ascending: false })
      .limit(4),
  ]);

  const rows = [...(daily ?? [])].reverse() as DailyMetric[];
  const latest = rows.at(-1);
  const currency = latest?.currency_code ?? 'TZS';
  const totals = rows.reduce(
    (total, row) => ({
      created: total.created + Number(row.jobs_created ?? 0),
      completed: total.completed + Number(row.jobs_completed ?? 0),
      gbv: total.gbv + Number(row.gross_booking_value ?? 0),
      net: total.net + Number(row.net_revenue ?? 0),
    }),
    { created: 0, completed: 0, gbv: 0, net: 0 },
  );
  const completionRate = totals.created ? Math.round((totals.completed / totals.created) * 100) : 0;
  const chartPoints = (column: 'jobs_created' | 'gross_booking_value') =>
    rows.map((row) => ({
      label: new Intl.DateTimeFormat('en', { month: 'short', day: 'numeric' }).format(
        new Date(`${row.metric_date}T12:00:00Z`),
      ),
      value: Number(row[column] ?? 0),
    }));
  const actions = [
    {
      label: 'Safety alerts',
      count: Number(live?.open_sos_alerts ?? 0),
      hint: 'open SOS alerts',
      href: '/incidents?status=open&type=sos',
      tone: 'red',
    },
    {
      label: 'Document reviews',
      count: pendingVerifications.count ?? 0,
      hint: 'awaiting verification',
      href: '/verifications',
      tone: 'amber',
    },
    {
      label: 'Unassigned tickets',
      count: unassignedTickets.count ?? 0,
      hint: 'need an owner',
      href: '/support?queue=unassigned',
      tone: 'blue',
    },
    {
      label: 'Refunds in progress',
      count: refundsWaiting.count ?? 0,
      hint: 'need monitoring',
      href: '/payments#refunds-waiting',
      tone: 'violet',
    },
  ];

  return (
    <>
      <PageHeader
        title="Dashboard"
        description="A live view of marketplace health, growth, and the work that needs leadership attention."
        actions={
          <>
            <Link className="btn" href="/analytics">
              Detailed reports
            </Link>
            <Link className="btn btn-primary" href="/dashboard">
              Refresh data
            </Link>
          </>
        }
      />

      {liveError || dailyError ? (
        <div className="notice notice-error">
          Some analytics could not be refreshed. Live operational counts may still be available.
        </div>
      ) : null}

      <section className="dashboard-hero" aria-labelledby="marketplace-summary">
        <div>
          <p className="dashboard-eyebrow">Marketplace pulse</p>
          <h2 id="marketplace-summary">Your operation is in view.</h2>
          <p>
            {compactNumber(live?.active_users)} active people across{' '}
            {compactNumber(live?.active_jobs)} live jobs. The figures below combine the platform’s
            live and daily reporting data.
          </p>
        </div>
        <div className="dashboard-hero-status">
          <span className="dashboard-live-dot" />
          <span>Live operational snapshot</span>
          <small>Updated {formatDate(live?.generated_at)}</small>
        </div>
      </section>

      <section className="dashboard-summary-grid" aria-label="Marketplace summary">
        <SummaryCard
          label="Active jobs"
          value={live?.active_jobs ?? 0}
          note={`${live?.jobs_last_24h ?? 0} new jobs in the last 24 hours`}
        />
        <SummaryCard
          label="Booking value"
          value={formatMoney(live?.gbv_last_7d, currency)}
          note="Gross booking value, last 7 days"
          tone="green"
        />
        <SummaryCard
          label="Verified drivers"
          value={compactNumber(live?.verified_drivers)}
          note={`${compactNumber(latest?.active_drivers)} active in the latest daily report`}
          tone="violet"
        />
        <SummaryCard
          label="Open disputes"
          value={live?.open_disputes ?? 0}
          note={`${live?.open_tickets ?? 0} support tickets currently open`}
          tone="amber"
        />
      </section>

      <section className="dashboard-content-grid" aria-label="Performance charts">
        <article className="card dashboard-panel dashboard-trend-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Demand</p>
              <h2>Job volume</h2>
              <p>Jobs created over the last {rows.length || 14} recorded days.</p>
            </div>
            <strong>{compactNumber(totals.created)}</strong>
          </div>
          <TrendChart points={chartPoints('jobs_created')} />
          <div className="dashboard-chart-foot">
            <span>{completionRate}% completed</span>
            <span>{compactNumber(totals.completed)} completed jobs</span>
          </div>
        </article>
        <article className="card dashboard-panel dashboard-trend-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Revenue</p>
              <h2>Booking value</h2>
              <p>Gross booking value across the same reporting window.</p>
            </div>
            <strong>{formatMoney(totals.gbv, currency)}</strong>
          </div>
          <TrendChart points={chartPoints('gross_booking_value')} color="#14b88a" />
          <div className="dashboard-chart-foot">
            <span>{formatMoney(totals.net, currency)} net revenue</span>
            <span>{rows.length} recorded days</span>
          </div>
        </article>
      </section>

      <section
        className="dashboard-content-grid"
        aria-label="Action centre and marketplace quality"
      >
        <article className="card dashboard-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Action centre</p>
              <h2>Pending work</h2>
              <p>Move work that can affect customers, drivers, or cash flow.</p>
            </div>
            <Link className="dashboard-text-link" href="/tools">
              All tools →
            </Link>
          </div>
          <div className="dashboard-action-list">
            {actions.map((action) => (
              <Link
                className={`dashboard-action dashboard-action-${action.tone}`}
                href={action.href}
                key={action.label}
              >
                <span className="dashboard-action-count">{action.count}</span>
                <span>
                  <strong>{action.label}</strong>
                  <small>{action.hint}</small>
                </span>
                <span aria-hidden="true">→</span>
              </Link>
            ))}
          </div>
        </article>
        <article className="card dashboard-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Service quality</p>
              <h2>Latest marketplace health</h2>
              <p>
                {latest
                  ? `Based on ${latest.metric_date}.`
                  : 'Available after daily metrics are recorded.'}
              </p>
            </div>
          </div>
          <dl className="dashboard-health-list">
            <div>
              <dt>Driver acceptance</dt>
              <dd>{percent(latest?.avg_acceptance_rate)}</dd>
              <span className="dashboard-meter">
                <i style={{ width: percent(latest?.avg_acceptance_rate) }} />
              </span>
            </div>
            <div>
              <dt>Average rating</dt>
              <dd>
                {latest?.avg_rating == null ? '—' : `${Number(latest.avg_rating).toFixed(1)} / 5`}
              </dd>
              <span className="dashboard-meter">
                <i
                  style={{ width: `${((Number(latest?.avg_rating ?? 0) / 5) * 100).toFixed(0)}%` }}
                />
              </span>
            </div>
            <div>
              <dt>Average completion</dt>
              <dd>
                {latest?.avg_completion_minutes == null
                  ? '—'
                  : `${Math.round(latest.avg_completion_minutes)} min`}
              </dd>
              <span className="dashboard-meter">
                <i
                  style={{
                    width: `${Math.max(10, Math.min(100, 100 - Number(latest?.avg_completion_minutes ?? 0)))}%`,
                  }}
                />
              </span>
            </div>
          </dl>
        </article>
      </section>

      <section className="dashboard-bottom-grid" aria-label="Recent activity and quick actions">
        <article className="card dashboard-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Latest activity</p>
              <h2>Newest jobs</h2>
            </div>
            <Link className="dashboard-text-link" href="/jobs">
              View jobs →
            </Link>
          </div>
          <div className="dashboard-activity-list">
            {(recentJobs.data ?? []).map((job) => (
              <Link className="dashboard-activity" href={`/jobs/${job.id}`} key={job.id}>
                <span className="dashboard-activity-icon dashboard-icon-blue">↗</span>
                <span>
                  <strong>Job {shortId(job.id)}</strong>
                  <small>
                    {formatAgo(job.created_at)} · {titleize(job.status)}
                  </small>
                </span>
                <em>
                  {job.final_amount == null
                    ? '—'
                    : formatMoney(job.final_amount, job.final_currency_code ?? currency)}
                </em>
              </Link>
            ))}
            {!recentJobs.data?.length ? (
              <p className="dashboard-empty">No jobs have been recorded yet.</p>
            ) : null}
          </div>
        </article>
        <article className="card dashboard-panel">
          <div className="dashboard-panel-head">
            <div>
              <p className="dashboard-eyebrow">Quick actions</p>
              <h2>Lead the operation</h2>
            </div>
          </div>
          <div className="dashboard-quick-actions">
            <Link href="/analytics">
              Open detailed reports <span>→</span>
            </Link>
            <Link href="/drivers">
              Review drivers <span>→</span>
            </Link>
            <Link href="/payments">
              Monitor payments <span>→</span>
            </Link>
            <Link href="/staff">
              Manage staff access <span>→</span>
            </Link>
          </div>
          {(recentTickets.data ?? []).some((ticket) => ticket.priority === 'urgent') ? (
            <Link className="dashboard-urgent-note" href="/support">
              An urgent support ticket has just arrived. Review it now →
            </Link>
          ) : null}
        </article>
      </section>
    </>
  );
}
