import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { PageHeader } from '@/components/page-header';
import { RowMenu, type MenuItem } from '@/components/row-menu';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref } from '@/lib/fleet';

import { assignVehicleAction, setVehicleActiveAction } from '../actions';
import { FleetTabs } from '../fleet-tabs';
import type { Requirement } from '../document-fields';
import { AddVehicleDialog } from './add-vehicle-dialog';
import { vehicleCatalogue } from './catalogue';

export const dynamic = 'force-dynamic';

export type FleetVehicleRow = {
  vehicle_id: string;
  registration_number: string;
  vehicle_type: string;
  make: string | null;
  model: string | null;
  year: number | null;
  color: string | null;
  capacity_kg: number;
  capacity_m3: number | null;
  verification_status: string;
  rejection_reason: string | null;
  is_active: boolean;
  driver_id: string | null;
  driver_name: string | null;
  documents_pending: number;
  documents_rejected: number;
  created_at: string;
};

export default async function FleetVehiclesPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ctx = await fleetContext(await searchParams);
  const [{ data, error }, { data: canManage }, catalogue, { data: profile }] = await Promise.all([
    ctx.supabase.rpc('fleet_vehicle_list', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'vehicles' }),
    vehicleCatalogue(ctx.supabase),
    ctx.supabase.rpc('fleet_profile', { p_fleet: ctx.fleetId }),
  ]);
  const vehicles = (data ?? []) as FleetVehicleRow[];
  // The same document catalogue the driver app asks for (migration 0192).
  const { data: requirements } = await ctx.supabase.rpc('document_requirements', {
    p_kind: 'vehicle',
    p_country: (profile as { country_id?: string } | null)?.country_id ?? null,
  });
  const back = fleetHref('/fleet/vehicles', ctx.query);
  const fields = (vehicleId: string, extra: Record<string, string> = {}) => ({
    fleet_id: ctx.fleetId,
    vehicle_id: vehicleId,
    back,
    ...extra,
  });

  return (
    <>
      <PageHeader
        title="Vehicles"
        description="Vehicles your fleet runs. A vehicle can take jobs once SafeShift has verified its documents and a verified driver is assigned to it."
        actions={
          canManage ? (
            <AddVehicleDialog
              cities={(profile as { cities?: { id: string; name: string }[] } | null)?.cities ?? []}
              fleetId={ctx.fleetId}
              makes={catalogue.makes}
              models={catalogue.models}
              query={ctx.query}
              requirements={(requirements ?? []) as Requirement[]}
              types={catalogue.types}
            />
          ) : undefined
        }
      />
      <FleetTabs
        current="/fleet/vehicles"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <div className="card">
        <DataTable
          columns={['Vehicle', 'Type', 'Capacity', 'Verification', 'Driver']}
          empty="No vehicles yet. Add your first vehicle."
          rows={vehicles.map((v) => [
            <div key="r">
              <Link className="mono" href={fleetHref(`/fleet/vehicles/${v.vehicle_id}`, ctx.query)}>
                {v.registration_number}
              </Link>
              <div className="small muted">
                {[v.make, v.model, v.year, v.color].filter(Boolean).join(' · ')}
                {!v.is_active ? ' · Retired' : ''}
              </div>
            </div>,
            v.vehicle_type,
            `${Number(v.capacity_kg).toLocaleString('en')} kg${v.capacity_m3 ? ` · ${v.capacity_m3} m³` : ''}`,
            <div key="s">
              {v.is_active ? (
                <StatusBadge value={v.verification_status} />
              ) : (
                <StatusBadge value="disabled" label="Retired" />
              )}
              {v.documents_rejected > 0 ? (
                <div className="small" style={{ color: 'var(--red)' }}>
                  {v.documents_rejected} document{v.documents_rejected === 1 ? '' : 's'} rejected
                </div>
              ) : v.documents_pending > 0 ? (
                <div className="small muted">{v.documents_pending} awaiting checks</div>
              ) : null}
            </div>,
            v.driver_id ? (
              <Link href={fleetHref(`/fleet/drivers/${v.driver_id}`, ctx.query)} key="d">
                {v.driver_name ?? 'Driver'}
              </Link>
            ) : (
              <span className="small muted" key="d">
                Not assigned
              </span>
            ),
          ])}
          actions={vehicles.map((v) => {
            const items: MenuItem[] = [];
            if (canManage && v.driver_id) {
              items.push({
                kind: 'form',
                label: 'Unassign driver',
                action: assignVehicleAction,
                fields: fields(v.vehicle_id, { driver_id: '' }),
              });
            }
            if (canManage && v.is_active) {
              items.push({
                kind: 'form',
                label: 'Retire vehicle',
                action: setVehicleActiveAction,
                fields: fields(v.vehicle_id, { active: 'false' }),
                reason: `Why is ${v.registration_number} being retired?`,
                danger: true,
              });
            }
            if (canManage && !v.is_active) {
              items.push({
                kind: 'form',
                label: 'Return to service',
                action: setVehicleActiveAction,
                fields: fields(v.vehicle_id, { active: 'true' }),
              });
            }
            return (
              <span className="inline" key={v.vehicle_id} style={{ gap: 6 }}>
                <Link
                  className="btn btn-sm"
                  href={fleetHref(`/fleet/vehicles/${v.vehicle_id}`, ctx.query)}
                >
                  Open
                </Link>
                {items.length ? <RowMenu items={items} /> : null}
              </span>
            );
          })}
        />
      </div>
    </>
  );
}
