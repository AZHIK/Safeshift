import { friendlyError } from '@/lib/errors';
import { FormDialog } from '@/components/modal';
import Link from 'next/link';
import { notFound } from 'next/navigation';

import { ConfirmSubmit } from '@/components/confirm-submit';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { formatDate, formatMoney } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { VERSION_STATUS_LABEL, versionStatus, type VersionStatus } from '@/lib/pricing/draft';
import { createClient } from '@/lib/supabase/server';

import {
  createDraftAction,
  deletePricingPlanAction,
  setPricingPlanActiveAction,
  updatePricingPlanAction,
} from '../actions';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

const STATUS_TONE: Record<VersionStatus, string> = {
  draft: 'amber',
  scheduled: 'violet',
  active: 'green',
  superseded: 'gray',
};

type Named = { name?: string | null } | null;
type Version = {
  id: string;
  version_number: number;
  currency_code: string;
  effective_from: string;
  effective_to: string | null;
  published_at: string | null;
  notes: string | null;
  pricing_plan_base_rates:
    | {
        base_fare: number;
        per_km_rate: number;
        per_min_rate: number;
        minimum_charge: number;
        vat_rate: number;
      }[]
    | null;
};
type Plan = {
  id: string;
  code: string;
  name: string;
  description: string | null;
  is_active: boolean;
  countries: Named;
  cities: Named;
  service_zones: Named;
  vehicle_types: Named;
  pricing_plan_versions: Version[] | null;
};

export default async function PricingPlanPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('pricing');
  const [{ id }, query] = await Promise.all([params, searchParams]);
  const supabase = await createClient();

  const { data, error } = await supabase
    .from('pricing_plans')
    .select(
      'id, code, name, description, is_active, countries(name), cities(name), service_zones(name), vehicle_types(name), pricing_plan_versions(id, version_number, currency_code, effective_from, effective_to, published_at, notes)',
    )
    .eq('id', id)
    .maybeSingle();
  if (error) {
    return (
      <>
        <PageHeader title="Pricing plan" />
        <div className="notice notice-error">{friendlyError(error.message)}</div>
      </>
    );
  }
  if (!data) notFound();

  const plan = data as unknown as Plan;
  const versionIds = (plan.pricing_plan_versions ?? []).map((version) => version.id);
  const { data: baseRateData, error: baseRateError } = versionIds.length
    ? await supabase
        .from('pricing_plan_base_rates')
        .select(
          'pricing_plan_version_id, base_fare, per_km_rate, per_min_rate, minimum_charge, vat_rate',
        )
        .in('pricing_plan_version_id', versionIds)
    : { data: [], error: null };
  const baseRatesByVersion = new Map(
    (
      (baseRateData ?? []) as unknown as ({ pricing_plan_version_id: string } & NonNullable<
        Version['pricing_plan_base_rates']
      >[number])[]
    ).map((rate) => [rate.pricing_plan_version_id, rate]),
  );
  for (const version of plan.pricing_plan_versions ?? []) {
    const rate = baseRatesByVersion.get(version.id);
    version.pricing_plan_base_rates = rate ? [rate] : [];
  }
  const { data: usageData, error: usageError } = await supabase.rpc(
    'admin_pricing_version_usage',
    { p_plan_id: plan.id },
  );
  const quoteCounts = new Map(
    ((usageData ?? []) as { version_id: string; quote_count: number }[]).map((u) => [
      u.version_id,
      Number(u.quote_count ?? 0),
    ]),
  );

  const now = new Date();
  const versions = [...(plan.pricing_plan_versions ?? [])]
    .sort((a, b) => b.version_number - a.version_number)
    .map((v) => {
      const status = versionStatus(v, now);
      const quotes = quoteCounts.get(v.id) ?? 0;
      // A published version nobody has been quoted with can still be corrected in place.
      const editableInPlace =
        !usageError && (status === 'active' || status === 'scheduled') && quotes === 0;
      return { ...v, status, quotes, editableInPlace };
    });
  const draft = versions.find((v) => v.status === 'draft');
  const hasPublished = versions.some((v) => v.status !== 'draft');
  const live = versions.filter((v) => v.status === 'active' || v.status === 'scheduled');
  const latestLive = live[0];
  const canActivate = live.length > 0;

  return (
    <>
      <PageHeader
        title={plan.name}
        description={`${plan.cities?.name ?? ''}, ${plan.countries?.name ?? ''} · ${plan.vehicle_types?.name ?? 'Any vehicle'}${plan.service_zones?.name ? ` · ${plan.service_zones.name}` : ''}`}
        actions={
          <>
            <Link className="btn" href="/pricing">
              All plans
            </Link>
            {draft ? (
              <Link className="btn btn-primary" href={`/pricing/${plan.id}/versions/${draft.id}`}>
                Continue draft v{draft.version_number}
              </Link>
            ) : latestLive?.editableInPlace ? (
              <Link
                className="btn btn-primary"
                href={`/pricing/${plan.id}/versions/${latestLive.id}`}
              >
                Edit prices
              </Link>
            ) : hasPublished ? (
              <form action={createDraftAction}>
                <input type="hidden" name="plan_id" value={plan.id} />
                <button className="btn btn-primary" type="submit">
                  Change rates
                </button>
              </form>
            ) : null}
          </>
        }
      />
      <Notice searchParams={query} />
      {baseRateError ? (
        <div className="notice notice-error">{friendlyError(baseRateError.message)}</div>
      ) : null}
      {usageError ? (
        <div className="notice notice-error">{friendlyError(usageError.message)}</div>
      ) : null}

      <div className="split">
        <div className="card">
          <div className="card-pad" style={{ paddingBottom: 0 }}>
            <h2 className="card-title">Versions</h2>
            <p className="card-sub">
              A published version can be edited until it prices its first quote; after that it
              never changes and new rates go through a draft. Quotes use the active version at
              booking time; a scheduled version takes over at its start.
            </p>
          </div>
          <DataTable
            columns={['Version', 'Status', 'In force', 'Rates', 'Quotes', 'Notes']}
            empty="This plan has no versions."
            actions={versions.map((v) => (
              <RecordActions
                key={v.id}
                table="pricing_plan_versions"
                id={v.id}
                generic="view"
                label={`Actions for v${v.version_number}`}
                items={[
                  {
                    kind: 'link',
                    label:
                      v.status === 'draft' || v.editableInPlace ? 'Edit prices' : 'View prices',
                    href: `/pricing/${plan.id}/versions/${v.id}`,
                  },
                  ...(!draft && v.status !== 'draft'
                    ? [
                        {
                          kind: 'form' as const,
                          label:
                            v.status === 'superseded'
                              ? 'Restore as draft'
                              : 'Change prices (new draft)',
                          action: createDraftAction,
                          fields: { plan_id: plan.id, source_version_id: v.id },
                        },
                      ]
                    : []),
                ]}
              />
            ))}
            rows={versions.map((v) => {
              const rates = v.pricing_plan_base_rates?.[0];
              return [
                <strong key="n">v{v.version_number}</strong>,
                <span key="s" className={`badge badge-${STATUS_TONE[v.status]}`}>
                  {VERSION_STATUS_LABEL[v.status]}
                </span>,
                v.status === 'draft' ? (
                  <span key="w" className="muted">
                    Not published
                  </span>
                ) : (
                  <span key="w" className="nowrap">
                    {formatDate(v.effective_from)}
                    {v.effective_to ? ` – ${formatDate(v.effective_to)}` : ' onwards'}
                  </span>
                ),
                rates ? (
                  <div key="r">
                    <div className="nowrap">
                      {formatMoney(rates.base_fare, v.currency_code)} base ·{' '}
                      {formatMoney(rates.per_km_rate, v.currency_code)}/km ·{' '}
                      {formatMoney(rates.per_min_rate, v.currency_code)}/min
                    </div>
                    <div className="small muted">
                      Minimum {formatMoney(rates.minimum_charge, v.currency_code)} · VAT{' '}
                      {Number(rates.vat_rate ?? 0) * 100}%
                    </div>
                  </div>
                ) : (
                  '—'
                ),
                v.status === 'draft' ? (
                  <span key="q" className="muted">
                    —
                  </span>
                ) : (
                  <span key="q" title={v.quotes === 0 ? 'Still editable' : 'Locked by quotes'}>
                    {v.quotes}
                  </span>
                ),
                <span key="notes" className="small truncate">
                  {v.notes ?? ''}
                </span>,
              ];
            })}
          />
        </div>

        <div className="section-stack">
          <div className="card card-pad">
            <h2 className="card-title">Plan details</h2>
            <p className="card-sub">
              <strong>{plan.name}</strong> · {plan.is_active ? 'Active' : 'Inactive'}
              {plan.description ? (
                <>
                  <br />
                  {plan.description}
                </>
              ) : null}
            </p>
            <FormDialog buttonClassName="btn" title="Edit plan details" trigger="Edit plan details">
              <form action={updatePricingPlanAction} className="form">
                <input type="hidden" name="plan_id" value={plan.id} />
                <label className="field">
                  Name
                  <input className="input" name="name" defaultValue={plan.name} required />
                </label>
                <label className="field">
                  Description
                  <textarea
                    className="input"
                    name="description"
                    defaultValue={plan.description ?? ''}
                    rows={3}
                  />
                </label>
                <div className="small muted">
                  Code <span className="mono">{plan.code}</span> and scope are fixed once created.
                </div>
                <button className="btn btn-primary" type="submit">
                  Save details
                </button>
              </form>
            </FormDialog>
          </div>

          <div className="card card-pad" id="activation">
            <h2 className="card-title">Activation</h2>
            {plan.is_active ? (
              <>
                <p className="card-sub">
                  <span className="badge badge-green">Active</span> New bookings in{' '}
                  {plan.cities?.name ?? 'this city'} for {plan.vehicle_types?.name ?? 'any vehicle'}{' '}
                  are priced with this plan.
                </p>
                <form action={setPricingPlanActiveAction}>
                  <input type="hidden" name="plan_id" value={plan.id} />
                  <input type="hidden" name="active" value="false" />
                  <ConfirmSubmit
                    message={`Deactivate "${plan.name}"? Bookings it covers can no longer be priced until another plan applies.`}
                  >
                    Deactivate plan
                  </ConfirmSubmit>
                </form>
              </>
            ) : canActivate ? (
              <>
                <p className="card-sub">
                  <span className="badge badge-gray">Inactive</span> Not used for any booking yet.
                  Review the version{live.length > 1 ? 's' : ''} and preview a few fares before
                  activating.
                </p>
                <ul className="small" style={{ margin: '0 0 10px', paddingLeft: 18 }}>
                  {live.map((v) => {
                    const rates = v.pricing_plan_base_rates?.[0];
                    return (
                      <li key={v.id}>
                        <Link href={`/pricing/${plan.id}/versions/${v.id}`}>
                          v{v.version_number}
                        </Link>{' '}
                        {VERSION_STATUS_LABEL[v.status].toLowerCase()} from{' '}
                        {formatDate(v.effective_from)}
                        {rates
                          ? ` · ${formatMoney(rates.base_fare, v.currency_code)} base, ${formatMoney(rates.per_km_rate, v.currency_code)}/km`
                          : ''}
                      </li>
                    );
                  })}
                </ul>
                <form action={setPricingPlanActiveAction}>
                  <input type="hidden" name="plan_id" value={plan.id} />
                  <input type="hidden" name="active" value="true" />
                  <ConfirmSubmit
                    className="btn btn-primary"
                    message={`Activate "${plan.name}"? From now on, new bookings in ${plan.cities?.name ?? 'this city'} for ${plan.vehicle_types?.name ?? 'any vehicle'} will be priced with v${latestLive.version_number}${latestLive.status === 'scheduled' ? ` once it starts on ${formatDate(latestLive.effective_from)}` : ''}.`}
                  >
                    Activate plan
                  </ConfirmSubmit>
                </form>
              </>
            ) : (
              <p className="card-sub">
                <span className="badge badge-gray">Inactive</span> Publish a version before this
                plan can be activated.
                {draft ? (
                  <>
                    {' '}
                    <Link href={`/pricing/${plan.id}/versions/${draft.id}`}>
                      Open draft v{draft.version_number}
                    </Link>
                  </>
                ) : null}
              </p>
            )}
          </div>

          <div className="card card-pad">
            <h2 className="card-title">Delete plan</h2>
            <p className="small muted">
              Only plans that have never priced a quote can be deleted. Deactivate the plan
              otherwise.
            </p>
            <form action={deletePricingPlanAction}>
              <input type="hidden" name="plan_id" value={plan.id} />
              <ConfirmSubmit
                message={`Delete "${plan.name}" and all its versions? This cannot be undone.`}
              >
                Delete plan
              </ConfirmSubmit>
            </form>
          </div>
        </div>
      </div>
    </>
  );
}
