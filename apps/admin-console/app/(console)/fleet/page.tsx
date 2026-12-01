import Link from 'next/link';

import { MetricCard } from '@/components/metric-card';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate, formatMoney } from '@/lib/format';

import { FleetTabs } from './fleet-tabs';

export const dynamic = 'force-dynamic';

type Overview = {
  fleet: {
    id: string;
    name: string;
    trading_name: string | null;
    registration_number: string | null;
    is_active: boolean;
    verified_at: string | null;
    commission_rate_override: number | null;
    payout_phone_set: boolean;
    city: string | null;
    country: string | null;
  };
  drivers: { total: number; verified: number; online: number; without_vehicle: number };
  vehicles: { total: number; verified: number; pending: number; unassigned: number };
  active_jobs: number;
  month: {
    jobs: number;
    gross: number;
    commission: number;
    net: number;
    currency: string | null;
  } | null;
  documents_pending: number;
};

/** The fleet's home: how it stands today and what needs doing. */
export default async function FleetOverviewPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ctx = await fleetContext(await searchParams);
  const { data, error } = await ctx.supabase.rpc('fleet_overview', { p_fleet: ctx.fleetId });
  const overview = data as Overview | null;
  const href = (path: string) => fleetHref(path, ctx.query);

  if (error || !overview) {
    return (
      <>
        <PageHeader title="My fleet" />
        <div className="notice notice-error">
          {friendlyError(error?.message ?? 'Fleet not found.')}
        </div>
      </>
    );
  }

  const { fleet, drivers, vehicles, month } = overview;
  const todo: { text: string; href: string; action: string }[] = [];
  if (!fleet.is_active)
    todo.push({
      text: 'Your fleet is suspended. Contact SafeShift support.',
      href: href('/fleet/settings'),
      action: 'Fleet details',
    });
  if (drivers.total === 0)
    todo.push({
      text: 'Add your first driver.',
      href: href('/fleet/drivers'),
      action: 'Add driver',
    });
  if (vehicles.total === 0)
    todo.push({
      text: 'Add your first vehicle.',
      href: href('/fleet/vehicles'),
      action: 'Add vehicle',
    });
  if (drivers.total > drivers.verified)
    todo.push({
      text: `${drivers.total - drivers.verified} driver${drivers.total - drivers.verified === 1 ? ' is' : 's are'} not verified yet. Upload their documents so SafeShift can check them.`,
      href: href('/fleet/drivers'),
      action: 'Drivers',
    });
  if (vehicles.total > vehicles.verified)
    todo.push({
      text: `${vehicles.total - vehicles.verified} vehicle${vehicles.total - vehicles.verified === 1 ? ' is' : 's are'} not verified yet. Upload the registration and insurance documents.`,
      href: href('/fleet/vehicles'),
      action: 'Vehicles',
    });
  if (drivers.without_vehicle > 0 && vehicles.unassigned > 0)
    todo.push({
      text: `${drivers.without_vehicle} driver${drivers.without_vehicle === 1 ? ' has' : 's have'} no vehicle and ${vehicles.unassigned} vehicle${vehicles.unassigned === 1 ? ' is' : 's are'} free. Assign them so they can take jobs.`,
      href: href('/fleet/vehicles'),
      action: 'Assign',
    });
  if (!fleet.payout_phone_set)
    todo.push({
      text: 'Add the mobile-money number your drivers’ earnings are paid to. Until then, payouts go to your own phone number.',
      href: href('/fleet/settings'),
      action: 'Payout account',
    });

  return (
    <>
      <PageHeader
        title={fleet.name}
        description={[
          fleet.trading_name,
          fleet.registration_number ? `Registration ${fleet.registration_number}` : null,
          [fleet.city, fleet.country].filter(Boolean).join(', '),
        ]
          .filter(Boolean)
          .join(' · ')}
        actions={
          <span className="inline" style={{ gap: 6 }}>
            <StatusBadge
              value={fleet.is_active ? 'active' : 'disabled'}
              label={fleet.is_active ? 'Active' : 'Suspended'}
            />
            <StatusBadge
              value={fleet.verified_at ? 'verified' : 'pending'}
              label={
                fleet.verified_at ? `Verified ${formatDate(fleet.verified_at)}` : 'Not verified yet'
              }
            />
          </span>
        }
      />
      <FleetTabs current="/fleet" fleetId={ctx.fleetId} owned={ctx.owned} query={ctx.query} />

      <div className="grid grid-4" style={{ marginBottom: 18 }}>
        <MetricCard
          label="Drivers"
          value={drivers.total}
          note={`${drivers.verified} verified · ${drivers.online} online now`}
        />
        <MetricCard
          label="Vehicles"
          value={vehicles.total}
          note={`${vehicles.verified} verified · ${vehicles.pending} awaiting checks`}
        />
        <MetricCard
          label="Jobs in progress"
          value={overview.active_jobs}
          note="Accepted and not yet completed"
        />
        {month ? (
          <MetricCard
            label="Earned this month"
            value={formatMoney(month.net, month.currency ?? 'TZS')}
            note={`${month.jobs} job${month.jobs === 1 ? '' : 's'} · ${formatMoney(month.commission, month.currency ?? 'TZS')} SafeShift commission`}
          />
        ) : (
          <MetricCard label="Documents awaiting checks" value={overview.documents_pending} />
        )}
      </div>

      <div className="card card-pad">
        <h2 className="card-title">What needs doing</h2>
        {todo.length === 0 ? (
          <p className="muted small">
            Nothing right now. Your drivers and vehicles are verified and ready for jobs.
          </p>
        ) : (
          <ul className="todo-list" style={{ marginTop: 10 }}>
            {todo.map((item) => (
              <li key={item.text}>
                <span>{item.text}</span>
                <Link className="btn btn-sm" href={item.href}>
                  {item.action}
                </Link>
              </li>
            ))}
          </ul>
        )}
        {overview.documents_pending > 0 ? (
          <p className="small muted" style={{ marginTop: 12 }}>
            {overview.documents_pending} verification request
            {overview.documents_pending === 1 ? ' is' : 's are'} with SafeShift’s checks team.
          </p>
        ) : null}
        {fleet.commission_rate_override != null ? (
          <p className="small muted" style={{ marginTop: 6 }}>
            SafeShift commission on your fleet’s jobs: {fleet.commission_rate_override}%.
          </p>
        ) : null}
      </div>
    </>
  );
}
