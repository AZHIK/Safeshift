import { friendlyError } from '@/lib/errors';
import Link from 'next/link';


import {
  createCargoTypeAction,
  createVehicleTypeAction,
  deleteCargoTypeAction,
  deleteVehicleTypeAction,
  toggleCargoTypeAction,
  toggleVehicleTypeAction,
} from '@/app/actions/admin';
import { CargoTypeFields, VehicleTypeFields } from '@/components/catalog-form';
import { DataTable } from '@/components/data-table';
import { FormDialog } from '@/components/modal';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { RecordActions } from '@/components/record-actions';
import { StatusBadge } from '@/components/status-badge';
import { loadCargoCategories, loadCountries, loadVehicleTypeCodes } from '@/lib/catalog';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

export default async function CatalogPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('catalog');
  const params = await searchParams;
  const supabase = await createClient();

  const [
    { data: vehicleTypes, error: vehicleError },
    { data: cargoTypes, error: cargoError },
    countries,
    categories,
    vehicleTypeCodes,
  ] = await Promise.all([
    supabase
      .from('vehicle_types')
      .select(
        'id, code, name, icon_url, country_id, capacity_kg_min, capacity_kg_max, display_order, is_active, countries(name, iso_code)',
      )
      .order('display_order')
      .limit(200),
    supabase
      .from('cargo_types')
      .select(
        'id, code, name, icon_url, country_id, category_id, display_order, is_active, cargo_categories(name), countries(name, iso_code)',
      )
      .order('display_order')
      .limit(200),
    loadCountries(supabase),
    loadCargoCategories(supabase),
    loadVehicleTypeCodes(supabase),
  ]);

  const vehicleRows = (vehicleTypes ?? []).map((type) => {
    const country = type.countries as { name?: string; iso_code?: string } | null;
    return [
      <div key="c">
        <Link href={`/catalog/vehicle-types/${type.id}`}>
          <strong>{type.name}</strong>
        </Link>
        <div className="small muted mono">{type.code}</div>
      </div>,
      <span className="small" key="s">
        {country ? `${country.name} (${country.iso_code})` : 'All countries'}
      </span>,
      <span className="small mono" key="cap">
        {type.capacity_kg_min}–{type.capacity_kg_max} kg
      </span>,
      <span className="small mono" key="i">
        {type.icon_url ?? '—'}
      </span>,
      <span className="small" key="o">
        {type.display_order}
      </span>,
      <StatusBadge key="b" value={type.is_active ? 'active' : 'disabled'} />,
    ];
  });

  const cargoRows = (cargoTypes ?? []).map((type) => {
    const country = type.countries as { name?: string; iso_code?: string } | null;
    const category = type.cargo_categories as { name?: string } | null;
    return [
      <div key="c">
        <Link href={`/catalog/cargo-types/${type.id}`}>
          <strong>{type.name}</strong>
        </Link>
        <div className="small muted mono">{type.code}</div>
      </div>,
      <span className="small" key="s">
        {country ? `${country.name} (${country.iso_code})` : 'All countries'}
      </span>,
      <span className="small" key="cat">
        {category?.name ?? '—'}
      </span>,
      <span className="small mono" key="i">
        {type.icon_url ?? '—'}
      </span>,
      <span className="small" key="o">
        {type.display_order}
      </span>,
      <StatusBadge key="b" value={type.is_active ? 'active' : 'disabled'} />,
    ];
  });

  return (
    <>
      <PageHeader
        title="Vehicle and cargo types"
        description="The vehicle types and cargo types the customer and driver apps read. Select a name to edit it. Nothing is hard-coded in the apps: a row that is missing here is a row the apps never show, and a deactivated row disappears from both."
      />
      <Notice searchParams={params} />
      {vehicleError ? <div className="notice notice-error">{friendlyError(vehicleError.message)}</div> : null}
      {cargoError ? <div className="notice notice-error">{friendlyError(cargoError.message)}</div> : null}

      <div className="section-stack">
        <div className="card" id="vehicle-types">
          <div className="card-pad" style={{ paddingBottom: 0 }}>
            <h2 className="card-title">Vehicle types</h2>
            <p className="card-sub">
              Sizes a customer can book and a driver can register. Active rows appear in the booking
              flow and in the driver onboarding form.
            </p>
          </div>
          <DataTable
            columns={['Vehicle type', 'Countries', 'Capacity', 'Icon', 'Order', 'Status']}
            rows={vehicleRows}
            actions={(vehicleTypes ?? []).map((type) => (
              <RecordActions
                key={type.id}
                table="vehicle_types"
                id={type.id}
                generic="view"
                label={`Actions for ${type.name}`}
                items={[
                  { kind: 'link', label: 'Edit', href: `/catalog/vehicle-types/${type.id}` },
                  {
                    kind: 'form',
                    label: type.is_active ? 'Deactivate' : 'Activate',
                    action: toggleVehicleTypeAction,
                    fields: { id: type.id, active: type.is_active ? 'false' : 'true' },
                  },
                  {
                    kind: 'form',
                    label: 'Delete',
                    action: deleteVehicleTypeAction,
                    fields: { id: type.id },
                    confirm: `Delete ${type.name}? If trips or prices still use it, deactivate it instead.`,
                    danger: true,
                  },
                ]}
              />
            ))}
            empty="No vehicle categories yet. Use Add vehicle type — until then the apps show no vehicles."
          />
          <div className="card-pad">
            <FormDialog
              description="The code is the durable key pricing rules refer to. The icon is stored in the catalogue bucket."
              title="Add a vehicle type"
              trigger="Add vehicle type"
              wide
            >
              <form action={createVehicleTypeAction} className="form" encType="multipart/form-data">
                <VehicleTypeFields defaults={{}} countries={countries} />
                <div>
                  <button className="btn btn-primary" type="submit">
                    Add vehicle type
                  </button>
                </div>
              </form>
            </FormDialog>
          </div>
        </div>

        <div className="card" id="cargo-types">
          <div className="card-pad" style={{ paddingBottom: 0 }}>
            <h2 className="card-title">Cargo types</h2>
            <p className="card-sub">
              What a customer says they are moving. Active rows appear as the cargo chips in the
              booking flow.
            </p>
          </div>
          <DataTable
            columns={['Cargo type', 'Countries', 'Category', 'Icon', 'Order', 'Status']}
            rows={cargoRows}
            actions={(cargoTypes ?? []).map((type) => (
              <RecordActions
                key={type.id}
                table="cargo_types"
                id={type.id}
                generic="view"
                label={`Actions for ${type.name}`}
                items={[
                  { kind: 'link', label: 'Edit', href: `/catalog/cargo-types/${type.id}` },
                  {
                    kind: 'form',
                    label: type.is_active ? 'Deactivate' : 'Activate',
                    action: toggleCargoTypeAction,
                    fields: { id: type.id, active: type.is_active ? 'false' : 'true' },
                  },
                  {
                    kind: 'form',
                    label: 'Delete',
                    action: deleteCargoTypeAction,
                    fields: { id: type.id },
                    confirm: `Delete ${type.name}? If trips or prices still use it, deactivate it instead.`,
                    danger: true,
                  },
                ]}
              />
            ))}
            empty="No cargo types yet. Use Add vehicle type — until then the apps show no cargo options."
          />
          <div className="card-pad">
            <FormDialog
              description="An empty allow list means the cargo may travel in any vehicle type. Prohibited codes are rejected by the capability check."
              title="Add a cargo type"
              trigger="Add cargo type"
              wide
            >
              <form action={createCargoTypeAction} className="form" encType="multipart/form-data">
                <CargoTypeFields
                  defaults={{}}
                  countries={countries}
                  categories={categories}
                  vehicleTypeCodes={vehicleTypeCodes}
                />
                <div>
                  <button className="btn btn-primary" type="submit">
                    Add cargo type
                  </button>
                </div>
              </form>
            </FormDialog>
          </div>
        </div>
      </div>
    </>
  );
}
