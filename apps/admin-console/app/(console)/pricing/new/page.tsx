import Link from 'next/link';

import { PageHeader } from '@/components/page-header';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

import { NewPlanWorkspace, type NewPlanLookups } from './new-plan-workspace';

export const dynamic = 'force-dynamic';

type Row = Record<string, unknown>;
const rows = (data: unknown) => (data ?? []) as Row[];
const text = (value: unknown) => (value === null || value === undefined ? null : String(value));

/** One form holding everything a pricing plan needs. */
export default async function NewPricingPlanPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('pricing');
  const params = await searchParams;
  const supabase = await createClient();

  const [countries, currencies, cities, vehicleTypes, cargoTypes, equipment, zones, tariffs] =
    await Promise.all([
      supabase
        .from('countries')
        .select('id, name, default_currency_id')
        .eq('is_active', true)
        .order('name'),
      supabase.from('currencies').select('id, code'),
      supabase.from('cities').select('id, name, country_id').eq('is_active', true).order('name'),
      supabase
        .from('vehicle_types')
        .select('id, name, country_id')
        .eq('is_active', true)
        .order('display_order'),
      supabase
        .from('cargo_types')
        .select('id, name, country_id')
        .eq('is_active', true)
        .order('display_order'),
      supabase
        .from('vehicle_equipment_catalog')
        .select('id, name')
        .eq('is_active', true)
        .order('name'),
      supabase
        .from('service_zones')
        .select('id, name, city_id')
        .eq('is_active', true)
        .order('name'),
      supabase
        .from('regulated_tariffs')
        .select('id, name, country_id')
        .eq('is_active', true)
        .order('name'),
    ]);

  const currencyCode = new Map(rows(currencies.data).map((c) => [String(c.id), String(c.code)]));
  const lookups: NewPlanLookups = {
    countries: rows(countries.data).map((c) => ({
      id: String(c.id),
      name: String(c.name),
      currency: currencyCode.get(String(c.default_currency_id)) ?? 'TZS',
    })),
    cities: rows(cities.data).map((c) => ({
      id: String(c.id),
      name: String(c.name),
      scope: text(c.country_id),
    })),
    vehicleTypes: rows(vehicleTypes.data).map((v) => ({
      id: String(v.id),
      name: String(v.name),
      scope: text(v.country_id),
    })),
    cargoTypes: rows(cargoTypes.data).map((c) => ({
      id: String(c.id),
      name: String(c.name),
      scope: text(c.country_id),
    })),
    equipment: rows(equipment.data).map((e) => ({ id: String(e.id), name: String(e.name) })),
    zones: rows(zones.data).map((z) => ({
      id: String(z.id),
      name: String(z.name),
      scope: text(z.city_id),
    })),
    tariffs: rows(tariffs.data).map((t) => ({
      id: String(t.id),
      name: String(t.name),
      scope: text(t.country_id),
    })),
  };

  const vehicleTypeId = typeof params.vehicle_type_id === 'string' ? params.vehicle_type_id : '';

  return (
    <>
      <PageHeader
        title="New pricing plan"
        description="Everything the plan needs, in one form. It is saved as an inactive plan with a draft version 1: preview it, publish it, then activate the plan."
        actions={
          <Link className="btn" href="/pricing">
            Cancel
          </Link>
        }
      />
      <NewPlanWorkspace lookups={lookups} initialVehicleTypeId={vehicleTypeId} />
    </>
  );
}
