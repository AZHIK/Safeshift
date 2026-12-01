import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { PageHeader } from '@/components/page-header';
import { RowMenu } from '@/components/row-menu';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

import { removeDriverAction } from '../actions';
import { FleetTabs } from '../fleet-tabs';
import type { Requirement } from '../document-fields';
import { AddDriverDialog } from './add-driver-dialog';

export const dynamic = 'force-dynamic';

export type FleetDriver = {
  driver_id: string;
  full_name: string | null;
  phone: string | null;
  email: string | null;
  verification_status: string;
  is_available: boolean;
  location_updated_at: string | null;
  vehicle_id: string | null;
  vehicle_registration: string | null;
  total_trips: number;
  rating: number;
  joined_at: string;
  active_job_id: string | null;
  documents_pending: number;
  documents_rejected: number;
};

export default async function FleetDriversPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ctx = await fleetContext(await searchParams);
  const [{ data, error }, { data: profile }, { data: canManage }] = await Promise.all([
    ctx.supabase.rpc('fleet_driver_list', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_profile', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'drivers' }),
  ]);
  const drivers = (data ?? []) as FleetDriver[];
  // The same document catalogue the driver app asks for (migration 0192).
  const { data: requirements } = await ctx.supabase.rpc('document_requirements', {
    p_kind: 'driver',
    p_country: (profile as { country_id?: string } | null)?.country_id ?? null,
  });
  const fleet = (profile ?? {}) as {
    cities?: { id: string; name: string }[];
    primary_city_id?: string | null;
  };
  const back = fleetHref('/fleet/drivers', ctx.query);

  return (
    <>
      <PageHeader
        title="Drivers"
        description="The people who drive for your fleet. A driver can take jobs once SafeShift has verified their documents and they have a verified vehicle."
        actions={
          canManage ? (
            <AddDriverDialog
              cities={fleet.cities ?? []}
              defaultCity={fleet.primary_city_id ?? null}
              driverPath="/fleet/drivers"
              fleetId={ctx.fleetId}
              requirements={(requirements ?? []) as Requirement[]}
              query={ctx.query}
            />
          ) : undefined
        }
      />
      <FleetTabs
        current="/fleet/drivers"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <div className="card">
        <DataTable
          columns={['Driver', 'Verification', 'Vehicle', 'Now', 'Trips', 'In fleet since']}
          empty="No drivers yet. Add your first driver."
          rows={drivers.map((driver) => [
            <div key="n">
              <Link href={fleetHref(`/fleet/drivers/${driver.driver_id}`, ctx.query)}>
                {driver.full_name ?? 'Driver'}
              </Link>
              <div className="small muted">{driver.phone ?? driver.email ?? ''}</div>
            </div>,
            <div key="v">
              <StatusBadge value={driver.verification_status} />
              {driver.documents_rejected > 0 ? (
                <div className="small" style={{ color: 'var(--red)' }}>
                  {driver.documents_rejected} document{driver.documents_rejected === 1 ? '' : 's'}{' '}
                  rejected
                </div>
              ) : driver.documents_pending > 0 ? (
                <div className="small muted">{driver.documents_pending} awaiting checks</div>
              ) : null}
            </div>,
            driver.vehicle_registration ? (
              <Link key="c" href={fleetHref(`/fleet/vehicles/${driver.vehicle_id}`, ctx.query)}>
                {driver.vehicle_registration}
              </Link>
            ) : (
              <span className="small muted" key="c">
                No vehicle
              </span>
            ),
            driver.active_job_id ? (
              <StatusBadge key="o" value="processing" label="On a job" />
            ) : (
              <StatusBadge
                key="o"
                value={driver.is_available ? 'active' : 'disabled'}
                label={driver.is_available ? 'Online' : 'Offline'}
              />
            ),
            `${driver.total_trips} · ★ ${Number(driver.rating ?? 0).toFixed(1)}`,
            <span className="small muted" key="j">
              {formatDate(driver.joined_at)}
            </span>,
          ])}
          actions={drivers.map((driver) => (
            <span className="inline" key={driver.driver_id} style={{ gap: 6 }}>
              <Link
                className="btn btn-sm"
                href={fleetHref(`/fleet/drivers/${driver.driver_id}`, ctx.query)}
              >
                Open
              </Link>
              {canManage ? (
                <RowMenu
                  items={[
                    {
                      kind: 'form',
                      label: 'Remove from fleet',
                      action: removeDriverAction,
                      fields: { fleet_id: ctx.fleetId, driver_id: driver.driver_id, back },
                      reason: `Why is ${driver.full_name ?? 'this driver'} leaving the fleet?`,
                      confirm: `Remove ${driver.full_name ?? 'this driver'} from your fleet? Their account stays, but they can no longer drive your vehicles.`,
                      danger: true,
                    },
                  ]}
                />
              ) : null}
            </span>
          ))}
        />
      </div>
    </>
  );
}
