'use client';

import { useRouter } from 'next/navigation';
import { useCallback, useMemo, useState } from 'react';

import { QuickAddButton } from '@/components/quick-create';
import {
  emptyDraft,
  validatePlanDetails,
  type PlanDetails,
  type PricingDraft,
} from '@/lib/pricing/draft';

import { createPricingPlanAction, type SaveDraftResult } from '../actions';
import { DraftEditor, type Option } from '../[id]/versions/[versionId]/draft-editor';

/** `scope` is the country (or city, for zones) a choice belongs to; null means everywhere. */
type Scoped = Option & { scope: string | null };

export type NewPlanLookups = {
  countries: (Option & { currency: string })[];
  cities: Scoped[];
  vehicleTypes: Scoped[];
  cargoTypes: Scoped[];
  equipment: Option[];
  zones: Scoped[];
  tariffs: Scoped[];
};

const inScope = (list: Scoped[], scope: string): Option[] =>
  list.filter((o) => o.scope === null || o.scope === scope).map(({ id, name }) => ({ id, name }));

export function NewPlanWorkspace({
  lookups,
  initialVehicleTypeId,
}: {
  lookups: NewPlanLookups;
  initialVehicleTypeId: string;
}) {
  const router = useRouter();
  // Countries, cities and vehicle types added here with the "+" buttons.
  const [added, setAdded] = useState<{
    countries: NewPlanLookups['countries'];
    cities: Scoped[];
    vehicleTypes: Scoped[];
  }>({ countries: [], cities: [], vehicleTypes: [] });

  const countries = [...lookups.countries, ...added.countries];
  const firstCountry = countries[0];
  const [plan, setPlan] = useState<PlanDetails>(() => {
    const countryId = firstCountry?.id ?? '';
    const city = lookups.cities.find((c) => c.scope === countryId);
    const vehicle =
      lookups.vehicleTypes.find((v) => v.id === initialVehicleTypeId) ??
      lookups.vehicleTypes.find((v) => v.scope === null || v.scope === countryId);
    return {
      country_id: countryId,
      city_id: city?.id ?? '',
      vehicle_type_id: vehicle?.id ?? '',
      currency_code: firstCountry?.currency ?? 'TZS',
      name: '',
      code: '',
      description: '',
    };
  });
  const [initialDraft] = useState<PricingDraft>(emptyDraft);

  const cities = [...lookups.cities, ...added.cities].filter((c) => c.scope === plan.country_id);
  const vehicleTypes = inScope([...lookups.vehicleTypes, ...added.vehicleTypes], plan.country_id);

  // The rate card's choices follow the country and city picked above.
  const editorLookups = useMemo(
    () => ({
      cargoTypes: inScope(lookups.cargoTypes, plan.country_id),
      equipment: lookups.equipment,
      zones: lookups.zones
        .filter((z) => z.scope === plan.city_id)
        .map(({ id, name }) => ({ id, name })),
      vehicleTypes: inScope([...lookups.vehicleTypes, ...added.vehicleTypes], plan.country_id),
      tariffs: inScope(lookups.tariffs, plan.country_id),
    }),
    [lookups, added.vehicleTypes, plan.country_id, plan.city_id],
  );

  const planIssues = useMemo(() => validatePlanDetails(plan), [plan]);
  const set = (patch: Partial<PlanDetails>) => setPlan((p) => ({ ...p, ...patch }));

  function chooseCountry(countryId: string) {
    const country = countries.find((c) => c.id === countryId);
    const city = [...lookups.cities, ...added.cities].find((c) => c.scope === countryId);
    const keepVehicle = inScope([...lookups.vehicleTypes, ...added.vehicleTypes], countryId).some(
      (v) => v.id === plan.vehicle_type_id,
    );
    set({
      country_id: countryId,
      city_id: city?.id ?? '',
      vehicle_type_id: keepVehicle ? plan.vehicle_type_id : '',
      currency_code: country?.currency ?? plan.currency_code,
    });
  }

  const create = useCallback(
    async (draft: PricingDraft): Promise<SaveDraftResult> => {
      const result = await createPricingPlanAction(plan, draft);
      if (!result.ok) return result;
      router.push(
        `/pricing/${result.planId}/versions/${result.versionId}?ok=${encodeURIComponent(
          'Plan created as an inactive draft. Preview the fares, then publish version 1.',
        )}`,
      );
      return { ok: true };
    },
    [plan, router],
  );

  const details = (
    <section className="card card-pad" aria-label="Plan details">
      <h2 className="card-title">Plan details</h2>
      <p className="card-sub">Scope and code cannot change after the plan is created.</p>
      <div className="form-grid">
        <label className="field">
          Country
          <span className="select-with-add">
            <select
              className="input"
              value={plan.country_id}
              onChange={(e) => chooseCountry(e.target.value)}
            >
              {countries.length === 0 ? <option value="">No active countries</option> : null}
              {countries.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
            <QuickAddButton
              table="countries"
              onCreated={(o) => {
                setAdded((a) => ({
                  ...a,
                  countries: [...a.countries, { id: o.value, name: o.label, currency: 'TZS' }],
                }));
                set({ country_id: o.value, city_id: '', vehicle_type_id: '' });
              }}
            />
          </span>
        </label>
        <label className="field">
          City
          <span className="select-with-add">
            <select
              className="input"
              value={plan.city_id}
              onChange={(e) => set({ city_id: e.target.value })}
            >
              <option value="">{cities.length === 0 ? 'No active cities' : 'Choose a city'}</option>
              {cities.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
            <QuickAddButton
              table="cities"
              onCreated={(o) => {
                setAdded((a) => ({
                  ...a,
                  cities: [...a.cities, { id: o.value, name: o.label, scope: plan.country_id }],
                }));
                set({ city_id: o.value });
              }}
            />
          </span>
        </label>
        <label className="field">
          Vehicle type
          <span className="select-with-add">
            <select
              className="input"
              value={plan.vehicle_type_id}
              onChange={(e) => set({ vehicle_type_id: e.target.value })}
            >
              <option value="">Choose a vehicle type</option>
              {vehicleTypes.map((v) => (
                <option key={v.id} value={v.id}>
                  {v.name}
                </option>
              ))}
            </select>
            <QuickAddButton
              table="vehicle_types"
              onCreated={(o) => {
                setAdded((a) => ({
                  ...a,
                  vehicleTypes: [
                    ...a.vehicleTypes,
                    { id: o.value, name: o.label, scope: plan.country_id },
                  ],
                }));
                set({ vehicle_type_id: o.value });
              }}
            />
          </span>
        </label>
        <label className="field">
          Currency
          <input
            className="input"
            value={plan.currency_code}
            maxLength={3}
            onChange={(e) => set({ currency_code: e.target.value.toUpperCase() })}
          />
        </label>
        <label className="field">
          Name
          <input
            className="input"
            value={plan.name}
            placeholder="Dar es Salaam · Pickup"
            onChange={(e) => set({ name: e.target.value })}
          />
        </label>
        <label className="field">
          Code
          <input
            className="input mono"
            value={plan.code}
            placeholder="dar-pickup"
            onChange={(e) => set({ code: e.target.value.toLowerCase() })}
          />
        </label>
        <label className="field" style={{ gridColumn: '1 / -1' }}>
          Description
          <input
            className="input"
            value={plan.description}
            onChange={(e) => set({ description: e.target.value })}
          />
        </label>
      </div>
    </section>
  );

  return (
    <DraftEditor
      versionId=""
      initial={initialDraft}
      readOnly={false}
      currency={plan.currency_code || 'TZS'}
      lookups={editorLookups}
      header={details}
      extraIssues={planIssues}
      onSave={create}
      saveLabel="Create plan as draft"
      savableWhenClean
      pruneToLookups
    />
  );
}
