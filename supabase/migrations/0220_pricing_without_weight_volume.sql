-- ============================================================================
-- SafeShift — Migration 0220
-- Price never depends on weight or volume.
--
-- private.quote_calculate_core no longer looks up pricing_weight_tiers or
-- pricing_volume_tiers, and the regulated (legal) cap is matched on
-- distance bands only: kg/tonne bands no longer apply. weight_surcharge and
-- volume_surcharge are always 0 on new quotes.
--
-- The signature is unchanged so quote_calculate_and_persist keeps calling it;
-- p_weight_kg and p_volume_m3 are accepted and ignored. quote-calculate now
-- sends neither. The tier tables and old quotes are left untouched: published
-- pricing versions are immutable, and history keeps its recorded surcharges.
--
-- The body is migration 0201's definition with the weight and volume steps
-- removed. CREATE OR REPLACE keeps the existing grants.
-- ============================================================================

create or replace function private.quote_calculate_core(
  p_pricing_plan_version_id uuid,
  p_distance_km numeric,
  p_duration_min numeric,
  p_weight_kg numeric,
  p_volume_m3 numeric,
  p_cargo_type_id uuid,
  p_equipment_ids uuid[],
  p_zone_id uuid,
  p_waiting_minutes integer,
  p_stop_count integer,
  p_at_time timestamptz,
  p_loading_help boolean default false,
  p_unloading_help boolean default false
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_version            public.pricing_plan_versions%rowtype;
  v_base               public.pricing_plan_base_rates%rowtype;
  v_distance_charge    numeric := 0;
  v_time_charge        numeric := 0;
  v_cargo_surcharge    numeric := 0;
  v_equipment_surcharge numeric := 0;
  v_waiting_charge     numeric := 0;
  v_multi_stop_charge  numeric := 0;
  v_loading_charge     numeric := 0;
  v_unloading_charge   numeric := 0;
  v_component          numeric;
  v_component_base     numeric;
  v_pre_multiplier     numeric;
  v_zone_multiplier    numeric := 1;
  v_time_multiplier    numeric := 1;
  v_subtotal           numeric;
  v_vat                numeric;
  v_total              numeric;
  v_pre_cap_total      numeric;
  v_cap                numeric;
  v_is_capped          boolean := false;
  v_min_applied        boolean := false;
  v_tier               record;
  v_cargo              record;
  v_equipment          record;
  v_equipment_id       uuid;
  v_equipment_amount   numeric;
  v_overlap_km         numeric;
  v_covered_km         numeric := 0;
  v_distance_details   jsonb := '[]'::jsonb;
  v_time_details       jsonb := '[]'::jsonb;
  v_equipment_details  jsonb := '[]'::jsonb;
  v_match              record;
  v_local_ts           timestamp;
  v_dow                smallint;
  v_clock              time;
  v_equipment_ids      uuid[] := coalesce(p_equipment_ids, '{}'::uuid[]);
begin
  if p_distance_km is null or p_distance_km < 0 then
    raise exception 'distance_km must be >= 0' using errcode = '22023';
  end if;
  if p_duration_min is null or p_duration_min < 0 then
    raise exception 'duration_min must be >= 0' using errcode = '22023';
  end if;
  if p_waiting_minutes is null or p_waiting_minutes < 0 then
    raise exception 'waiting_minutes must be >= 0' using errcode = '22023';
  end if;
  if p_stop_count is null or p_stop_count < 2 then
    raise exception 'stop_count must be >= 2' using errcode = '22023';
  end if;
  if p_at_time is null then
    raise exception 'p_at_time is required' using errcode = '22004';
  end if;

  select * into v_version
  from public.pricing_plan_versions
  where id = p_pricing_plan_version_id;

  if not found then
    raise exception 'pricing plan version % not found', p_pricing_plan_version_id
      using errcode = 'P0002';
  end if;

  select * into v_base
  from public.pricing_plan_base_rates
  where pricing_plan_version_id = p_pricing_plan_version_id;

  if not found then
    raise exception 'pricing plan version % has no base rates', p_pricing_plan_version_id
      using errcode = 'P0002';
  end if;

  -- Distance: tier slices where present, base rate for any uncovered remainder.
  if p_distance_km > 0 and exists (
    select 1 from public.pricing_distance_tiers
    where pricing_plan_version_id = p_pricing_plan_version_id
  ) then
    for v_tier in
      select * from public.pricing_distance_tiers
      where pricing_plan_version_id = p_pricing_plan_version_id
      order by min_km, display_order
    loop
      v_overlap_km := greatest(
        0,
        least(coalesce(v_tier.max_km, p_distance_km), p_distance_km) - v_tier.min_km
      );

      if v_overlap_km > 0 then
        v_distance_charge := v_distance_charge + v_overlap_km * v_tier.per_km_rate;
        v_covered_km := v_covered_km + v_overlap_km;
        v_distance_details := v_distance_details || jsonb_build_object(
          'from_km', v_tier.min_km,
          'to_km', least(coalesce(v_tier.max_km, p_distance_km), p_distance_km),
          'km', round(v_overlap_km, 2),
          'per_km_rate', round(v_tier.per_km_rate, 2)
        );
      end if;
    end loop;

    if p_distance_km > v_covered_km then
      v_distance_charge := v_distance_charge + (p_distance_km - v_covered_km) * v_base.per_km_rate;
      v_distance_details := v_distance_details || jsonb_build_object(
        'from_km', v_covered_km,
        'to_km', p_distance_km,
        'km', round(p_distance_km - v_covered_km, 2),
        'per_km_rate', round(v_base.per_km_rate, 2),
        'source', 'base_rate'
      );
    end if;
  else
    v_distance_charge := p_distance_km * v_base.per_km_rate;
    if p_distance_km > 0 then
      v_distance_details := v_distance_details || jsonb_build_object(
        'from_km', 0,
        'to_km', p_distance_km,
        'km', round(p_distance_km, 2),
        'per_km_rate', round(v_base.per_km_rate, 2),
        'source', 'base_rate'
      );
    end if;
  end if;

  v_time_charge := p_duration_min * v_base.per_min_rate;
  v_component := v_base.base_fare + v_distance_charge + v_time_charge;

  -- Weight and volume never change the price (0220): no weight or volume
  -- tier is looked up and p_weight_kg / p_volume_m3 are ignored.
  v_component_base := v_component;

  -- Cargo surcharge.
  if p_cargo_type_id is not null then
    select * into v_cargo
    from public.pricing_cargo_surcharges
    where pricing_plan_version_id = p_pricing_plan_version_id
      and cargo_type_id = p_cargo_type_id;

    if found then
      if v_cargo.surcharge_type = 'flat_fee' then
        v_cargo_surcharge := v_cargo.surcharge_value;
      elsif v_cargo.surcharge_type = 'multiplier' then
        v_cargo_surcharge := v_component_base * (v_cargo.surcharge_value - 1);
      else
        v_cargo_surcharge := v_component_base * v_cargo.surcharge_value / 100.0;
      end if;
    end if;
  end if;

  -- Equipment surcharges (summed, each applied to the component base).
  foreach v_equipment_id in array v_equipment_ids loop
    select * into v_equipment
    from public.pricing_equipment_surcharges
    where pricing_plan_version_id = p_pricing_plan_version_id
      and equipment_id = v_equipment_id;

    if found then
      if v_equipment.surcharge_type = 'flat_fee' then
        v_equipment_amount := v_equipment.surcharge_value;
      else
        v_equipment_amount := v_component_base * (v_equipment.surcharge_value - 1);
      end if;

      v_equipment_surcharge := v_equipment_surcharge + v_equipment_amount;
      v_equipment_details := v_equipment_details || jsonb_build_object(
        'equipment_id', v_equipment_id,
        'surcharge_type', v_equipment.surcharge_type,
        'surcharge_value', v_equipment.surcharge_value,
        'amount', round(v_equipment_amount, 2)
      );
    end if;
  end loop;

  -- Waiting and multi-stop are net components and participate in the minimum
  -- charge and version multipliers, like every other component.
  v_waiting_charge := round(
    greatest(0, p_waiting_minutes - v_base.waiting_free_minutes) * v_base.waiting_per_min_rate,
    2
  );
  v_multi_stop_charge := round(
    greatest(0, p_stop_count - 2) * v_base.multi_stop_fee,
    2
  );

  v_pre_multiplier := v_component_base + v_cargo_surcharge + v_equipment_surcharge
                      + v_waiting_charge + v_multi_stop_charge;

  if v_pre_multiplier < v_base.minimum_charge then
    v_pre_multiplier := v_base.minimum_charge;
    v_min_applied := true;
  end if;

  -- Loading and unloading help are opt-in labour. They are added after the
  -- minimum charge, so choosing help always changes the price, and before the
  -- multipliers, like every other net component.
  if coalesce(p_loading_help, false) then
    v_loading_charge := round(v_base.loading_fee, 2);
  end if;
  if coalesce(p_unloading_help, false) then
    v_unloading_charge := round(v_base.unloading_fee, 2);
  end if;
  v_pre_multiplier := v_pre_multiplier + v_loading_charge + v_unloading_charge;

  -- Zone multiplier: a live dated override, else the version's multiplier.
  if p_zone_id is not null then
    v_zone_multiplier := private.zone_fare_multiplier(p_pricing_plan_version_id, p_zone_id, p_at_time);
  end if;

  -- Time multipliers: one best non-stacking match plus every stacking match.
  for v_match in
    select * from public.pricing_time_multipliers
    where pricing_plan_version_id = p_pricing_plan_version_id
      and not stacks
    order by priority desc, created_at, id
  loop
    v_local_ts := p_at_time at time zone v_match.timezone;
    v_dow := extract(dow from v_local_ts)::smallint;
    v_clock := v_local_ts::time;

    if v_dow = any(v_match.days_of_week)
       and (
         (v_match.start_time < v_match.end_time
           and v_clock >= v_match.start_time and v_clock < v_match.end_time)
         or
         (v_match.start_time >= v_match.end_time
           and (v_clock >= v_match.start_time or v_clock < v_match.end_time))
       )
    then
      v_time_multiplier := v_time_multiplier * v_match.multiplier;
      v_time_details := v_time_details || jsonb_build_object(
        'name', v_match.name,
        'multiplier', v_match.multiplier,
        'priority', v_match.priority,
        'stacks', false
      );
      exit;
    end if;
  end loop;

  for v_match in
    select * from public.pricing_time_multipliers
    where pricing_plan_version_id = p_pricing_plan_version_id
      and stacks
    order by priority desc, created_at, id
  loop
    v_local_ts := p_at_time at time zone v_match.timezone;
    v_dow := extract(dow from v_local_ts)::smallint;
    v_clock := v_local_ts::time;

    if v_dow = any(v_match.days_of_week)
       and (
         (v_match.start_time < v_match.end_time
           and v_clock >= v_match.start_time and v_clock < v_match.end_time)
         or
         (v_match.start_time >= v_match.end_time
           and (v_clock >= v_match.start_time or v_clock < v_match.end_time))
       )
    then
      v_time_multiplier := v_time_multiplier * v_match.multiplier;
      v_time_details := v_time_details || jsonb_build_object(
        'name', v_match.name,
        'multiplier', v_match.multiplier,
        'priority', v_match.priority,
        'stacks', true
      );
    end if;
  end loop;

  v_subtotal := v_pre_multiplier * v_zone_multiplier * v_time_multiplier;
  v_vat := round(v_subtotal * v_base.vat_rate, 2);
  v_total := round(v_subtotal + v_vat, 2);
  v_pre_cap_total := v_total;

  if v_version.regulated_tariff_id is not null then
    v_cap := public.regulated_max_fare(
      v_version.regulated_tariff_id, p_distance_km, null
    );

    if v_cap is not null and v_total > v_cap then
      -- The legal cap is a maximum total. Re-derive net and VAT from it so the
      -- breakdown remains internally consistent. The uncapped total is kept in
      -- breakdown_details.pre_regulated_total for audit.
      v_total := v_cap;
      v_subtotal := round(v_cap / (1 + v_base.vat_rate), 2);
      v_vat := round(v_cap - v_subtotal, 2);
      v_is_capped := true;
    end if;
  end if;

  return jsonb_build_object(
    'base_fare', round(v_base.base_fare, 2),
    'distance_charge', round(v_distance_charge, 2),
    'time_charge', round(v_time_charge, 2),
    'weight_surcharge', 0,
    'volume_surcharge', 0,
    'cargo_surcharge', round(v_cargo_surcharge, 2),
    'equipment_surcharge', round(v_equipment_surcharge, 2),
    'waiting_charge', v_waiting_charge,
    'multi_stop_charge', v_multi_stop_charge,
    'loading_charge', v_loading_charge,
    'unloading_charge', v_unloading_charge,
    'zone_multiplier', round(v_zone_multiplier, 4),
    'time_multiplier', round(v_time_multiplier, 4),
    'subtotal', round(v_subtotal, 2),
    'vat', v_vat,
    'total', v_total,
    'currency_code', v_base.currency_code,
    'vat_rate', v_base.vat_rate,
    'regulated_max_fare', v_cap,
    'is_capped', v_is_capped,
    'distance_km', p_distance_km,
    'duration_min', p_duration_min,
    'cargo_type_id', p_cargo_type_id,
    'stop_count', p_stop_count,
    'waiting_minutes', p_waiting_minutes,
    'breakdown_details', jsonb_build_object(
      'distance_tiers', v_distance_details,
      'cargo_type_id', p_cargo_type_id,
      'equipment', v_equipment_details,
      'time_multipliers', v_time_details,
      'minimum_charge_applied', v_min_applied,
      'pre_multiplier', round(v_pre_multiplier, 2),
      'pre_regulated_total', v_pre_cap_total,
      'waiting_free_minutes', v_base.waiting_free_minutes,
      'waiting_per_min_rate', v_base.waiting_per_min_rate,
      'multi_stop_fee', v_base.multi_stop_fee,
      'loading_fee', v_base.loading_fee,
      'unloading_fee', v_base.unloading_fee,
      'loading_help', coalesce(p_loading_help, false),
      'unloading_help', coalesce(p_unloading_help, false),
      'distance_km', p_distance_km,
      'duration_min', p_duration_min,
      'stop_count', p_stop_count,
      'waiting_minutes', p_waiting_minutes
    )
  );
end;
$$;

comment on function private.quote_calculate_core(uuid, numeric, numeric, numeric, numeric, uuid, uuid[], uuid, integer, integer, timestamptz, boolean, boolean) is
  'Fare for one pricing version: base, distance, time, cargo, equipment, waiting, stops and labour, then zone/time multipliers, VAT and the distance-based legal cap. Weight and volume are ignored.';

-- The admin pricing editor no longer offers weight or volume tiers.
comment on table public.pricing_weight_tiers is
  'Unused since 0220: price does not depend on weight. Kept for published-version history.';
comment on table public.pricing_volume_tiers is
  'Unused since 0220: price does not depend on volume. Kept for published-version history.';

-- ----------------------------------------------------------------------------
-- The console's fare preview prices with the same core as real quotes.
-- ----------------------------------------------------------------------------
-- quote_preview kept its own copy of the fare maths from 0050, including
-- weight and volume tiers, so the preview could disagree with what customers
-- are charged. It now delegates to private.quote_calculate_core. The
-- signature is unchanged; p_weight_kg and p_volume_m3 are ignored.
create or replace function public.quote_preview(
  p_pricing_plan_version_id uuid,
  p_distance_km numeric,
  p_duration_min numeric,
  p_weight_kg numeric,
  p_volume_m3 numeric,
  p_cargo_type_id uuid,
  p_equipment_ids uuid[],
  p_zone_id uuid,
  p_at_time timestamptz default now()
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.quote_calculate_core(
    p_pricing_plan_version_id,
    p_distance_km,
    p_duration_min,
    null,
    null,
    p_cargo_type_id,
    coalesce(p_equipment_ids, '{}'::uuid[]),
    p_zone_id,
    0,
    2,
    coalesce(p_at_time, now())
  );
$$;

comment on function public.quote_preview(uuid, numeric, numeric, numeric, numeric, uuid, uuid[], uuid, timestamptz) is
  'Fare preview for one pricing version, computed by private.quote_calculate_core exactly as real quotes are. Weight and volume are ignored.';
