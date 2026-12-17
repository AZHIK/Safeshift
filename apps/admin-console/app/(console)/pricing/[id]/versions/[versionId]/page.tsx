import { friendlyError } from '@/lib/errors';
import Link from 'next/link';
import { notFound } from 'next/navigation';

import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { formatDate } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { VERSION_STATUS_LABEL, draftFromVersion, versionStatus } from '@/lib/pricing/draft';
import { createClient } from '@/lib/supabase/server';

import { VersionWorkspace } from './version-workspace';

export const dynamic = 'force-dynamic';

type Plan = { id: string; name: string; country_id: string; city_id: string };
type Option = { id: string; name: string };

const toOptions = (rows: unknown[] | null): Option[] =>
  ((rows ?? []) as { id: string; name: string }[]).map((r) => ({
    id: String(r.id),
    name: String(r.name),
  }));

export default async function PricingVersionPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string; versionId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('pricing');
  const [{ id: planId, versionId }, query] = await Promise.all([params, searchParams]);
  const supabase = await createClient();

  const [{ data: planData }, { data: versionData, error }] = await Promise.all([
    supabase
      .from('pricing_plans')
      .select('id, name, country_id, city_id')
      .eq('id', planId)
      .maybeSingle(),
    supabase
      .from('pricing_plan_versions')
      .select(
        'id, pricing_plan_id, version_number, currency_code, effective_from, effective_to, published_at, published_by, superseded_by_version_id, regulated_tariff_id, notes, created_at',
      )
      .eq('id', versionId)
      .eq('pricing_plan_id', planId)
      .maybeSingle(),
  ]);
  if (error) {
    return (
      <>
        <PageHeader title="Pricing version" />
        <div className="notice notice-error">{friendlyError(error.message)}</div>
      </>
    );
  }
  if (!planData || !versionData) notFound();

  // Fetch the rate-card rows directly. Nested PostgREST embeds can return
  // empty child arrays even though their rows exist, which made saved values
  // appear as dashes and zeroes in the editor.
  const childTables = [
    'pricing_plan_base_rates',
    'pricing_distance_tiers',
    'pricing_weight_tiers',
    'pricing_volume_tiers',
    'pricing_cargo_surcharges',
    'pricing_equipment_surcharges',
    'pricing_time_multipliers',
    'pricing_zone_multipliers',
    'pricing_plan_zones',
    'pricing_plan_vehicle_types',
  ] as const;
  const childResults = await Promise.all(
    childTables.map((table) =>
      supabase.from(table).select('*').eq('pricing_plan_version_id', versionId),
    ),
  );
  const childError = childResults.find((result) => result.error)?.error;
  if (childError) {
    return (
      <>
        <PageHeader title="Pricing version" />
        <div className="notice notice-error">{friendlyError(childError.message)}</div>
      </>
    );
  }

  const plan = planData as Plan;
  const version = versionData as unknown as Record<string, unknown> & {
    version_number: number;
    currency_code: string;
    effective_from: string;
    effective_to: string | null;
    published_at: string | null;
  };
  childTables.forEach((table, index) => {
    version[table] = childResults[index].data ?? [];
  });
  const status = versionStatus(version);
  const isDraft = status === 'draft';

  // A published version that has not priced any quote can still be corrected.
  let quoteCount: number | null = null;
  if (!isDraft) {
    const { data: usage } = await supabase.rpc('admin_pricing_version_usage', {
      p_plan_id: planId,
    });
    const row = ((usage ?? []) as { version_id: string; quote_count: number }[]).find(
      (u) => u.version_id === versionId,
    );
    quoteCount = row ? Number(row.quote_count ?? 0) : null;
  }
  const editableInPlace =
    (status === 'active' || status === 'scheduled') && quoteCount === 0;

  const [cargo, equipment, zones, vehicles, tariffs] = await Promise.all([
    supabase
      .from('cargo_types')
      .select('id, name')
      .eq('is_active', true)
      .or(`country_id.is.null,country_id.eq.${plan.country_id}`)
      .order('display_order'),
    supabase
      .from('vehicle_equipment_catalog')
      .select('id, name')
      .eq('is_active', true)
      .order('name'),
    supabase
      .from('service_zones')
      .select('id, name')
      .eq('city_id', plan.city_id)
      .eq('is_active', true)
      .order('name'),
    supabase
      .from('vehicle_types')
      .select('id, name')
      .eq('is_active', true)
      .or(`country_id.is.null,country_id.eq.${plan.country_id}`)
      .order('display_order'),
    supabase
      .from('regulated_tariffs')
      .select('id, name')
      .eq('is_active', true)
      .or(`country_id.is.null,country_id.eq.${plan.country_id}`)
      .order('name'),
  ]);

  const inForce =
    status === 'draft'
      ? 'Not published yet'
      : `${formatDate(version.effective_from)}${version.effective_to ? ` – ${formatDate(version.effective_to)}` : ' onwards'}`;

  return (
    <>
      <PageHeader
        title={`${plan.name} · v${version.version_number}`}
        description={`${VERSION_STATUS_LABEL[status]} · ${inForce} · ${version.currency_code}`}
        actions={
          <Link className="btn" href={`/pricing/${plan.id}`}>
            Back to plan
          </Link>
        }
      />
      <Notice searchParams={query} />
      {editableInPlace ? (
        <div className="notice notice-info">
          This version is published but has not priced any quote yet, so you can still edit it.
          Saving changes it in place; once a quote uses it, it is locked and changes go through a
          new draft.
        </div>
      ) : !isDraft ? (
        <div className="notice notice-info">
          {quoteCount
            ? `This version has priced ${quoteCount} quote${quoteCount === 1 ? '' : 's'}, so it is kept as it is.`
            : 'This version is no longer in force, so it is kept as it is.'}{' '}
          To change rates, open a draft from the plan page.
        </div>
      ) : null}
      <VersionWorkspace
        planId={plan.id}
        versionId={versionId}
        mode={isDraft ? 'draft' : editableInPlace ? 'published-unused' : 'read-only'}
        initial={draftFromVersion(version)}
        currency={version.currency_code}
        lookups={{
          cargoTypes: toOptions(cargo.data),
          equipment: toOptions(equipment.data),
          zones: toOptions(zones.data),
          vehicleTypes: toOptions(vehicles.data),
          tariffs: toOptions(tariffs.data),
        }}
      />
    </>
  );
}
