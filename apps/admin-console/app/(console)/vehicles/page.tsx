import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { PageHeader } from '@/components/page-header';
import { RecordActions } from '@/components/record-actions';
import type { MenuItem } from '@/components/row-menu';
import { StatusBadge } from '@/components/status-badge';
import { hasPermission } from '@/lib/configuration/guard';
import { friendlyError } from '@/lib/errors';
import { formatDate } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { loadEntityNames } from '@/lib/record-labels';
import { createClient } from '@/lib/supabase/server';

import { setVehicleActiveAction } from './actions';

export const dynamic = 'force-dynamic';

const PAGE_SIZE = 50;
const STATUSES = ['pending', 'verified', 'rejected', 're_verification_due', 'suspended'];
const OWNERS = [
  { value: 'individual', label: 'Driver-owned' },
  { value: 'fleet', label: 'Fleet' },
  { value: 'business', label: 'Business' },
  { value: 'safeshift', label: 'SafeShift' },
];

type VehicleRow = {
  id: string;
  registration_number: string;
  owner_type: string;
  owner_profile_id: string | null;
  owner_fleet_id: string | null;
  owner_business_account_id: string | null;
  primary_driver_id: string | null;
  verification_status: string;
  is_active: boolean;
  capacity_kg: number;
  year: number | null;
  color: string | null;
  photo_urls: string[] | null;
  created_at: string;
  vehicle_types: { name: string } | null;
  fleets: { name: string } | null;
  vehicle_assignments: { driver_id: string; is_active: boolean }[] | null;
};

/** Every vehicle on the platform: find, check, retire or reinstate. */
export default async function VehiclesPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('vehicles');
  const sp = await searchParams;
  const one = (key: string) => (typeof sp[key] === 'string' ? (sp[key] as string).trim() : '');
  const q = one('q');
  const status = STATUSES.includes(one('status')) ? one('status') : '';
  const owner = OWNERS.some((o) => o.value === one('owner')) ? one('owner') : '';
  const active = ['yes', 'no'].includes(one('active')) ? one('active') : '';
  const page = Math.max(1, Number.parseInt(one('page') || '1', 10) || 1);

  const supabase = await createClient();
  let query = supabase
    .from('vehicles')
    .select(
      'id, registration_number, owner_type, owner_profile_id, owner_fleet_id, owner_business_account_id, primary_driver_id, verification_status, is_active, capacity_kg, year, color, photo_urls, created_at, vehicle_types(name), fleets(name), vehicle_assignments(driver_id, is_active)',
      { count: 'exact' },
    )
    .order('created_at', { ascending: false })
    .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
  if (q) query = query.ilike('registration_number', `%${q.replace(/[%_,()]/g, ' ')}%`);
  if (status) query = query.eq('verification_status', status);
  if (owner) query = query.eq('owner_type', owner);
  if (active) query = query.eq('is_active', active === 'yes');
  const [{ data, error, count }, mayManage] = await Promise.all([
    query,
    hasPermission('verify_vehicle').then(async (v) => v || (await hasPermission('manage_fleets'))),
  ]);
  const vehicles = (data ?? []) as unknown as VehicleRow[];
  const driverOf = (v: VehicleRow) =>
    v.vehicle_assignments?.find((a) => a.is_active)?.driver_id ?? v.primary_driver_id;
  const names = await loadEntityNames({
    profiles: vehicles.flatMap((v) => [v.owner_profile_id, driverOf(v)]),
    business_accounts: vehicles.map((v) => v.owner_business_account_id),
  });
  const person = (id: string | null) => (id ? (names.profiles?.[id] ?? 'Driver') : null);

  const params = new URLSearchParams();
  for (const [k, v] of Object.entries({ q, status, owner, active })) if (v) params.set(k, v);
  const listHref = (p: number) => {
    const next = new URLSearchParams(params);
    if (p > 1) next.set('page', String(p));
    const text = next.toString();
    return text ? `/vehicles?${text}` : '/vehicles';
  };
  const back = listHref(page);
  const total = count ?? vehicles.length;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  return (
    <>
      <PageHeader
        records={['vehicles']}
        title="Vehicles"
        description="Every vehicle registered on SafeShift: driver-owned, fleet and business. Open one to check its documents and decide verification."
      />
      <form className="card card-pad form-row" method="get" style={{ marginBottom: 16 }}>
        <label className="field">
          Registration
          <input className="input" defaultValue={q} name="q" placeholder="T 123 ABC" />
        </label>
        <label className="field">
          Verification
          <select className="input" defaultValue={status} name="status">
            <option value="">Any</option>
            {STATUSES.map((s) => (
              <option key={s} value={s}>
                {s.replaceAll('_', ' ')}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          Owner
          <select className="input" defaultValue={owner} name="owner">
            <option value="">Any</option>
            {OWNERS.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          In service
          <select className="input" defaultValue={active} name="active">
            <option value="">Any</option>
            <option value="yes">In service</option>
            <option value="no">Retired</option>
          </select>
        </label>
        <button className="btn btn-primary" type="submit">
          Filter
        </button>
        {params.toString() ? (
          <Link className="btn" href="/vehicles">
            Clear
          </Link>
        ) : null}
      </form>
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <div className="card">
        <DataTable
          columns={['Vehicle', 'Type', 'Owner', 'Driver', 'Verification', 'Added']}
          empty="No vehicles match these filters."
          rows={vehicles.map((v) => {
            const driver = driverOf(v);
            return [
              <div key="r">
                <Link className="mono" href={`/verifications/vehicles/${v.id}`}>
                  <strong>{v.registration_number}</strong>
                </Link>
                <div className="small muted">
                  {[v.year, v.color, `${Number(v.capacity_kg).toLocaleString('en')} kg`]
                    .filter(Boolean)
                    .join(' · ')}
                  {(v.photo_urls ?? []).length === 0 ? ' · no photo' : ''}
                </div>
              </div>,
              v.vehicle_types?.name ?? '—',
              <div key="o">
                {v.owner_type === 'fleet' ? (
                  <Link href={`/fleet?fleet=${v.owner_fleet_id}`}>{v.fleets?.name ?? 'Fleet'}</Link>
                ) : v.owner_type === 'individual' && v.owner_profile_id ? (
                  <Link href={`/drivers/${v.owner_profile_id}`}>{person(v.owner_profile_id)}</Link>
                ) : v.owner_type === 'business' ? (
                  (names.business_accounts?.[v.owner_business_account_id ?? ''] ?? 'Business')
                ) : (
                  'SafeShift'
                )}
                <div className="small muted">
                  {OWNERS.find((o) => o.value === v.owner_type)?.label}
                </div>
              </div>,
              driver ? (
                <Link href={`/drivers/${driver}`} key="d">
                  {person(driver)}
                </Link>
              ) : (
                <span className="small muted" key="d">
                  Not assigned
                </span>
              ),
              v.is_active ? (
                <StatusBadge key="s" value={v.verification_status} />
              ) : (
                <StatusBadge key="s" value="disabled" label="Retired" />
              ),
              <span className="small muted" key="a">
                {formatDate(v.created_at)}
              </span>,
            ];
          })}
          actions={vehicles.map((v) => {
            const items: MenuItem[] = [];
            if (mayManage) {
              items.push(
                v.is_active
                  ? {
                      kind: 'form',
                      label: 'Retire vehicle',
                      action: setVehicleActiveAction,
                      fields: { vehicle_id: v.id, active: 'false', back },
                      reason: `Why is ${v.registration_number} being retired? (kept in the audit log)`,
                      confirm: 'It stops taking jobs and its driver is unassigned.',
                      danger: true,
                    }
                  : {
                      kind: 'form',
                      label: 'Return to service',
                      action: setVehicleActiveAction,
                      fields: { vehicle_id: v.id, active: 'true', back },
                      confirm: 'The vehicle can take jobs again once verified.',
                    },
              );
            }
            if (v.owner_type === 'fleet' && v.owner_fleet_id) {
              items.push({
                kind: 'link',
                label: 'Open fleet',
                href: `/fleet?fleet=${v.owner_fleet_id}`,
              });
            }
            return (
              <RecordActions
                generic="view"
                id={v.id}
                items={items}
                key={v.id}
                label={`Actions for ${v.registration_number}`}
                table="vehicles"
                viewHref={`/verifications/vehicles/${v.id}`}
              />
            );
          })}
        />
      </div>
      {pages > 1 ? (
        <div className="inline" style={{ gap: 8, marginTop: 12, justifyContent: 'flex-end' }}>
          <span className="small muted">
            Page {page} of {pages} · {total} vehicles
          </span>
          {page > 1 ? (
            <Link className="btn btn-sm" href={listHref(page - 1)}>
              Previous
            </Link>
          ) : null}
          {page < pages ? (
            <Link className="btn btn-sm" href={listHref(page + 1)}>
              Next
            </Link>
          ) : null}
        </div>
      ) : (
        <p className="small muted" style={{ marginTop: 8 }}>
          {total} vehicle{total === 1 ? '' : 's'}
        </p>
      )}
    </>
  );
}
