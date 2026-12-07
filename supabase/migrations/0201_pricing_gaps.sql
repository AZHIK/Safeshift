-- ============================================================================
-- SafeShift — Migration 0201
-- Closes the pricing gaps between the quote engine and the booking flow.
--
--   1. Loading and unloading help are opt-in. When the customer asks for
--      them, the plan version's loading_fee / unloading_fee are charged. They
--      are added after the minimum charge and before the zone, time and surge
--      multipliers.
--   2. Extra stops are real addresses (quote_requests.waypoints). The stop
--      count, and so the multi-stop fee, follows from them. A new multi-stop
--      job gets ordered job_stops rows; the driver completes each extra stop
--      before arriving at the destination.
--   3. Requested equipment is validated against the catalogue, stored on the
--      quote request, and dispatch only offers the job to vehicles that carry
--      all of it.
--   4. Actual waiting at pickup is billed. The free window is the plan
--      version's waiting_free_minutes (it replaces the fixed 10 minutes,
--      also for no-show reports). When the driver verifies the cargo, minutes
--      beyond the window are charged at waiting_per_min_rate plus VAT, added
--      to jobs.final_amount and capped by the regulated tariff.
--   5. job_pay charges jobs.final_amount, so admin fare adjustments and
--      waiting charges are honoured by every payment path.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Columns
-- ----------------------------------------------------------------------------
alter table public.quote_requests
  add column if not exists loading_help boolean not null default false,
  add column if not exists unloading_help boolean not null default false,
  add column if not exists equipment_ids uuid[] not null default '{}'::uuid[],
  add column if not exists waypoints jsonb not null default '[]'::jsonb;

alter table public.quote_requests
  drop constraint if exists quote_requests_waypoints_check;
alter table public.quote_requests
  add constraint quote_requests_waypoints_check
  check (jsonb_typeof(waypoints) = 'array' and jsonb_array_length(waypoints) <= 8);

comment on column public.quote_requests.loading_help is
  'Customer asked the driver to help load. Charges the plan''s loading_fee.';
comment on column public.quote_requests.unloading_help is
  'Customer asked the driver to help unload. Charges the plan''s unloading_fee.';
comment on column public.quote_requests.equipment_ids is
  'Equipment the vehicle must carry. Priced by pricing_equipment_surcharges and enforced by dispatch.';
comment on column public.quote_requests.waypoints is
  'Extra stops between pickup and dropoff, in route order: [{lat, lng, address}].';

-- Earlier quotes kept requested equipment only in metadata.
update public.quote_requests
   set equipment_ids = array(
         select jsonb_array_elements_text(metadata -> 'equipment_ids')::uuid
       )
 where jsonb_typeof(metadata -> 'equipment_ids') = 'array'
   and jsonb_array_length(metadata -> 'equipment_ids') > 0
   and cardinality(equipment_ids) = 0;

alter table public.quotes
  add column if not exists loading_charge numeric(14,2) not null default 0,
  add column if not exists unloading_charge numeric(14,2) not null default 0;

alter table public.jobs
  add column if not exists waiting_charge numeric(14,2) not null default 0,
  add column if not exists waiting_minutes_billed integer not null default 0;

comment on column public.jobs.waiting_charge is
  'Amount (VAT included) added to final_amount for waiting at pickup beyond the free window.';
comment on column public.jobs.waiting_minutes_billed is
  'Minutes of pickup waiting that were billed.';

-- ----------------------------------------------------------------------------
-- 2. Fare core with opt-in labour
-- ----------------------------------------------------------------------------
drop function if exists private.quote_calculate_core(
  uuid, numeric, numeric, numeric, numeric, uuid, uuid[], uuid, integer, integer, timestamptz
);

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
  v_weight_surcharge   numeric := 0;
  v_volume_surcharge   numeric := 0;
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
  v_weight_tier        record;
  v_volume_tier        record;
  v_cargo              record;
  v_equipment          record;
  v_equipment_id       uuid;
  v_equipment_amount   numeric;
  v_overlap_km         numeric;
  v_covered_km         numeric := 0;
  v_distance_details   jsonb := '[]'::jsonb;
  v_weight_detail      jsonb;
  v_volume_detail      jsonb;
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
  if p_weight_kg is not null and p_weight_kg < 0 then
    raise exception 'weight_kg must be >= 0' using errcode = '22023';
  end if;
  if p_volume_m3 is not null and p_volume_m3 < 0 then
    raise exception 'volume_m3 must be >= 0' using errcode = '22023';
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

  -- Weight tier.
  if p_weight_kg is not null then
    select * into v_weight_tier
    from public.pricing_weight_tiers
    where pricing_plan_version_id = p_pricing_plan_version_id
      and p_weight_kg >= min_kg
      and (max_kg is null or p_weight_kg < max_kg)
    order by min_kg
    limit 1;

    if found then
      if v_weight_tier.surcharge_type = 'flat_fee' then
        v_weight_surcharge := v_weight_tier.surcharge_value;
      else
        v_weight_surcharge := v_component * (v_weight_tier.surcharge_value - 1);
      end if;

      v_weight_detail := jsonb_build_object(
        'min_kg', v_weight_tier.min_kg,
        'max_kg', v_weight_tier.max_kg,
        'surcharge_type', v_weight_tier.surcharge_type,
        'surcharge_value', v_weight_tier.surcharge_value
      );
    end if;
  end if;

  -- Volume tier.
  if p_volume_m3 is not null then
    select * into v_volume_tier
    from public.pricing_volume_tiers
    where pricing_plan_version_id = p_pricing_plan_version_id
      and p_volume_m3 >= min_m3
      and (max_m3 is null or p_volume_m3 < max_m3)
    order by min_m3
    limit 1;

    if found then
      if v_volume_tier.surcharge_type = 'flat_fee' then
        v_volume_surcharge := v_volume_tier.surcharge_value;
      else
        v_volume_surcharge := v_component * (v_volume_tier.surcharge_value - 1);
      end if;

      v_volume_detail := jsonb_build_object(
        'min_m3', v_volume_tier.min_m3,
        'max_m3', v_volume_tier.max_m3,
        'surcharge_type', v_volume_tier.surcharge_type,
        'surcharge_value', v_volume_tier.surcharge_value
      );
    end if;
  end if;

  v_component_base := v_component + v_weight_surcharge + v_volume_surcharge;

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
      v_version.regulated_tariff_id, p_distance_km, p_weight_kg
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
    'weight_surcharge', round(v_weight_surcharge, 2),
    'volume_surcharge', round(v_volume_surcharge, 2),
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
    'weight_kg', p_weight_kg,
    'volume_m3', p_volume_m3,
    'cargo_type_id', p_cargo_type_id,
    'stop_count', p_stop_count,
    'waiting_minutes', p_waiting_minutes,
    'breakdown_details', jsonb_build_object(
      'distance_tiers', v_distance_details,
      'weight_tier', v_weight_detail,
      'volume_tier', v_volume_detail,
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
      'weight_kg', p_weight_kg,
      'volume_m3', p_volume_m3,
      'stop_count', p_stop_count,
      'waiting_minutes', p_waiting_minutes
    )
  );
end;
$$;

revoke all on function private.quote_calculate_core(uuid, numeric, numeric, numeric, numeric, uuid, uuid[], uuid, integer, integer, timestamptz, boolean, boolean) from public, anon, authenticated;
grant execute on function private.quote_calculate_core(uuid, numeric, numeric, numeric, numeric, uuid, uuid[], uuid, integer, integer, timestamptz, boolean, boolean) to service_role;

-- ----------------------------------------------------------------------------
-- 3. Authoritative quote function: labour, extra stops, equipment
-- ----------------------------------------------------------------------------
drop function if exists public.quote_calculate_and_persist(
  uuid, extensions.geography, text, extensions.geography, text,
  uuid, uuid, numeric, numeric, timestamptz, integer, integer,
  uuid[], uuid, numeric, numeric, text, numeric, text[]
);

create or replace function public.quote_calculate_and_persist(
  p_customer_id uuid,
  p_pickup_location extensions.geography,
  p_pickup_address text,
  p_destination_location extensions.geography,
  p_destination_address text,
  p_vehicle_type_id uuid,
  p_cargo_type_id uuid,
  p_cargo_weight_kg numeric default null,
  p_cargo_volume_m3 numeric default null,
  p_scheduled_at timestamptz default null,
  p_stop_count integer default 2,
  p_waiting_minutes integer default 0,
  p_equipment_ids uuid[] default '{}'::uuid[],
  p_promo_code_id uuid default null,
  p_distance_km numeric default null,
  p_duration_min numeric default null,
  p_cargo_description text default null,
  p_declared_value_tzs numeric default null,
  p_cargo_photo_paths text[] default '{}'::text[],
  p_loading_help boolean default false,
  p_unloading_help boolean default false,
  p_waypoints jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_actor              uuid := auth.uid();
  v_now                timestamptz := now();
  v_city               public.cities%rowtype;
  v_zone_id            uuid;
  v_plan_id            uuid;
  v_plan_version_id    uuid;
  v_version            public.pricing_plan_versions%rowtype;
  v_plan               public.pricing_plans%rowtype;
  v_request_id         uuid := gen_random_uuid();
  v_quote_id           uuid := gen_random_uuid();
  v_distance_km        numeric;
  v_duration_min       numeric;
  v_scheduled_at       timestamptz := coalesce(p_scheduled_at, v_now);
  v_core               jsonb;
  v_surge              record;
  v_surge_multiplier   numeric := 1;
  v_vat_rate           numeric;
  v_subtotal           numeric;
  v_vat                numeric;
  v_total              numeric;
  v_cap                numeric;
  v_is_capped          boolean := false;
  v_promo              public.promo_codes%rowtype;
  v_promo_rules        record;
  v_promo_valid        boolean;
  v_promo_reason       text;
  v_discount           numeric := 0;
  v_promo_object       jsonb;
  v_breakdown          jsonb;
  v_session_id         text;
  v_equipment_ids      uuid[] := coalesce(p_equipment_ids, '{}'::uuid[]);
  v_photo_paths        text[] := coalesce(p_cargo_photo_paths, '{}'::text[]);
  v_match_count        integer;
  v_vehicle            public.vehicle_types%rowtype;
  v_cargo              public.cargo_types%rowtype;
  v_has_cargo          boolean := false;
  v_waypoints          jsonb := coalesce(p_waypoints, '[]'::jsonb);
  v_waypoint           jsonb;
  v_waypoint_point     extensions.geography;
  v_stop_count         integer;
  v_loading_help       boolean := coalesce(p_loading_help, false);
  v_unloading_help     boolean := coalesce(p_unloading_help, false);
begin
  -- 1. Authenticated customer (or trusted service/owner context).
  if v_actor is null and not private.is_service_context() then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  if v_actor is not null
     and v_actor <> p_customer_id
     and not private.is_service_context()
  then
    raise exception 'caller % cannot create a quote for customer %', v_actor, p_customer_id
      using errcode = '42501';
  end if;

  if p_customer_id is null then
    raise exception 'p_customer_id is required' using errcode = '22004';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = p_customer_id
      and p.is_active
  ) then
    raise exception 'customer profile % not found or inactive', p_customer_id
      using errcode = 'P0002';
  end if;

  if p_pickup_location is null or p_destination_location is null then
    raise exception 'pickup and destination locations are required' using errcode = '22004';
  end if;

  if p_pickup_address is null or btrim(p_pickup_address) = ''
     or p_destination_address is null or btrim(p_destination_address) = ''
  then
    raise exception 'pickup and destination addresses are required' using errcode = '22004';
  end if;

  if p_cargo_weight_kg is not null and p_cargo_weight_kg < 0 then
    raise exception 'cargo_weight_kg must be >= 0' using errcode = '22023';
  end if;

  if p_cargo_volume_m3 is not null and p_cargo_volume_m3 < 0 then
    raise exception 'cargo_volume_m3 must be >= 0' using errcode = '22023';
  end if;

  if p_declared_value_tzs is not null and p_declared_value_tzs < 0 then
    raise exception 'declared_value_tzs must be >= 0' using errcode = '22023';
  end if;

  if p_cargo_description is not null
     and length(btrim(p_cargo_description)) > 1000
  then
    raise exception 'cargo_description must be 1000 characters or fewer'
      using errcode = '22023';
  end if;

  if p_stop_count is null or p_stop_count < 2 then
    raise exception 'stop_count must be >= 2' using errcode = '22023';
  end if;

  -- Intermediate stops between pickup and dropoff, in route order. When
  -- they are given, they decide the stop count.
  if jsonb_typeof(v_waypoints) <> 'array' then
    raise exception 'waypoints must be a JSON array' using errcode = '22023';
  end if;

  if jsonb_array_length(v_waypoints) > 8 then
    raise exception 'a move can have at most 8 extra stops' using errcode = '22023';
  end if;

  for v_waypoint in select value from jsonb_array_elements(v_waypoints) loop
    if jsonb_typeof(v_waypoint) is distinct from 'object'
       or jsonb_typeof(v_waypoint -> 'lat') is distinct from 'number'
       or jsonb_typeof(v_waypoint -> 'lng') is distinct from 'number'
       or (v_waypoint ->> 'lat')::numeric not between -90 and 90
       or (v_waypoint ->> 'lng')::numeric not between -180 and 180
       or coalesce(btrim(v_waypoint ->> 'address'), '') = ''
       or length(v_waypoint ->> 'address') > 500
    then
      raise exception 'every extra stop needs a valid position and an address'
        using errcode = '22023';
    end if;
  end loop;

  v_stop_count := case
    when jsonb_array_length(v_waypoints) > 0 then 2 + jsonb_array_length(v_waypoints)
    else p_stop_count
  end;

  -- Equipment must exist in the catalogue; duplicates are charged once.
  select coalesce(array_agg(distinct e), '{}'::uuid[]) into v_equipment_ids
  from unnest(v_equipment_ids) e;

  if cardinality(v_equipment_ids) > 0 and (
    select count(*) from public.vehicle_equipment_catalog c
    where c.id = any(v_equipment_ids) and c.is_active
  ) <> cardinality(v_equipment_ids) then
    raise exception 'one of the requested equipment items is not available'
      using errcode = '22023';
  end if;

  if p_waiting_minutes is null or p_waiting_minutes < 0 then
    raise exception 'waiting_minutes must be >= 0' using errcode = '22023';
  end if;

  if p_distance_km is not null and p_distance_km < 0 then
    raise exception 'distance_km must be >= 0' using errcode = '22023';
  end if;

  if p_distance_km is not null and p_distance_km > 1000 then
    raise exception 'route distance is too long for a single move'
      using errcode = '22023';
  end if;

  if p_scheduled_at is not null and p_scheduled_at < v_now - interval '15 minutes' then
    raise exception 'scheduled time is in the past' using errcode = '22023';
  end if;

  if p_scheduled_at is not null and p_scheduled_at > v_now + interval '60 days' then
    raise exception 'moves can be scheduled at most 60 days ahead'
      using errcode = '22023';
  end if;

  -- 2. Derive city and service zone from the pickup point.
  select c.* into v_city
  from public.cities c
  where c.is_active
    and c.boundary is not null
    and extensions.ST_Covers(c.boundary, p_pickup_location)
  order by c.id
  limit 1;

  if not found then
    raise exception 'pickup point is outside every active service city'
      using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.cities c
    where c.is_active
      and c.boundary is not null
      and extensions.ST_Covers(c.boundary, p_destination_location)
  ) then
    raise exception 'destination point is outside every active service city'
      using errcode = '22023';
  end if;

  for v_waypoint in select value from jsonb_array_elements(v_waypoints) loop
    v_waypoint_point := extensions.ST_SetSRID(
      extensions.ST_MakePoint(
        (v_waypoint ->> 'lng')::double precision,
        (v_waypoint ->> 'lat')::double precision
      ),
      4326
    )::extensions.geography;

    if not exists (
      select 1 from public.cities c
      where c.is_active
        and c.boundary is not null
        and extensions.ST_Covers(c.boundary, v_waypoint_point)
    ) then
      raise exception 'the stop at % is outside every active service city',
        v_waypoint ->> 'address'
        using errcode = '22023';
    end if;
  end loop;

  select z.id into v_zone_id
  from public.service_zones z
  where z.city_id = v_city.id
    and z.is_active
    and z.boundary is not null
    and extensions.ST_Covers(z.boundary, p_pickup_location)
  order by z.id
  limit 1;

  if not exists (
    select 1 from public.vehicle_types vt
    where vt.id = p_vehicle_type_id
      and vt.is_active
      and (vt.country_id is null or vt.country_id = v_city.country_id)
  ) then
    raise exception 'vehicle type % is not available in %', p_vehicle_type_id, v_city.name
      using errcode = 'P0002';
  end if;

  select * into v_vehicle
  from public.vehicle_types vt
  where vt.id = p_vehicle_type_id;

  if p_cargo_type_id is not null then
    select * into v_cargo
    from public.cargo_types ct
    where ct.id = p_cargo_type_id
      and ct.is_active
      and (ct.country_id is null or ct.country_id = v_city.country_id);

    if not found then
      raise exception 'cargo type % is not available in %', p_cargo_type_id, v_city.name
        using errcode = 'P0002';
    end if;
    v_has_cargo := true;
  end if;

  -- 3. Load must fit the vehicle that was quoted.
  if p_cargo_weight_kg is not null and p_cargo_weight_kg > v_vehicle.capacity_kg_max then
    raise exception 'This load weighs % kg but a % carries at most % kg. Choose a larger vehicle.',
      round(p_cargo_weight_kg, 1), v_vehicle.name, round(v_vehicle.capacity_kg_max, 0)
      using errcode = '22023';
  end if;

  if p_cargo_volume_m3 is not null
     and v_vehicle.capacity_m3_max is not null
     and p_cargo_volume_m3 > v_vehicle.capacity_m3_max
  then
    raise exception 'This load is % m3 but a % carries at most % m3. Choose a larger vehicle.',
      round(p_cargo_volume_m3, 1), v_vehicle.name, round(v_vehicle.capacity_m3_max, 1)
      using errcode = '22023';
  end if;

  if v_has_cargo then
    if cardinality(v_cargo.allowed_vehicle_type_codes) > 0
       and not (v_vehicle.code = any(v_cargo.allowed_vehicle_type_codes))
    then
      raise exception 'Cargo type "%" cannot travel in a %. Choose an allowed vehicle.',
        v_cargo.name, v_vehicle.name
        using errcode = '22023';
    end if;

    if cardinality(v_cargo.prohibited_vehicle_type_codes) > 0
       and v_vehicle.code = any(v_cargo.prohibited_vehicle_type_codes)
    then
      raise exception 'Cargo type "%" cannot travel in a %. Choose another vehicle.',
        v_cargo.name, v_vehicle.name
        using errcode = '22023';
    end if;

    if v_cargo.requires_declared_value
       and (p_declared_value_tzs is null or p_declared_value_tzs <= 0)
    then
      raise exception 'Add an approximate value for % so the driver can handle it correctly.',
        v_cargo.name
        using errcode = '22023';
    end if;

    if p_declared_value_tzs is not null
       and v_cargo.max_value_tzs is not null
       and p_declared_value_tzs > v_cargo.max_value_tzs
    then
      raise exception 'Declared value exceeds the % limit for %. Split the load or contact support.',
        round(v_cargo.max_value_tzs, 0), v_cargo.name
        using errcode = '22023';
    end if;
  end if;

  -- 4. Distance and duration.
  if p_distance_km is null then
    v_distance_km := round(
      (extensions.ST_Distance(p_pickup_location, p_destination_location) / 1000.0)::numeric,
      2
    );
  else
    v_distance_km := round(p_distance_km, 2);
  end if;

  if v_distance_km < 0 then
    raise exception 'distance_km must be >= 0' using errcode = '22023';
  end if;

  if p_duration_min is null then
    -- Conservative 20 km/h urban average; callers with a routing engine should
    -- pass the routed duration explicitly.
    v_duration_min := greatest(1, ceil(v_distance_km / 20.0 * 60.0))::integer;
  else
    if p_duration_min < 0 then
      raise exception 'duration_min must be >= 0' using errcode = '22023';
    end if;
    v_duration_min := round(p_duration_min);
  end if;

  -- 5. Resolve the active plan, then its published version for now().
  v_plan_id := public.active_pricing_plan_for(
    v_city.id, v_zone_id, p_vehicle_type_id, v_now
  );

  if v_plan_id is null then
    raise exception 'no active pricing plan for city %, zone %, vehicle type %',
      v_city.id, coalesce(v_zone_id::text, 'none'), p_vehicle_type_id
      using errcode = 'P0002';
  end if;

  v_plan_version_id := public.active_pricing_plan_version(v_plan_id, v_now);

  if v_plan_version_id is null then
    raise exception 'no active published version for pricing plan %', v_plan_id
      using errcode = 'P0002';
  end if;

  select * into v_version
  from public.pricing_plan_versions
  where id = v_plan_version_id;

  select * into v_plan
  from public.pricing_plans
  where id = v_version.pricing_plan_id;

  -- 6. Fare core (scheduled time drives time-of-day multipliers).
  v_core := private.quote_calculate_core(
    v_plan_version_id,
    v_distance_km,
    v_duration_min,
    p_cargo_weight_kg,
    p_cargo_volume_m3,
    p_cargo_type_id,
    v_equipment_ids,
    v_zone_id,
    p_waiting_minutes,
    v_stop_count,
    v_scheduled_at,
    v_loading_help,
    v_unloading_help
  );

  v_vat_rate := (v_core ->> 'vat_rate')::numeric;
  v_cap := (v_core ->> 'regulated_max_fare')::numeric;
  v_is_capped := coalesce((v_core ->> 'is_capped')::boolean, false);

  -- 7. Highest matching active surge, if any (Decision F).
  select s.* into v_surge
  from public.surge_multipliers s
  where s.city_id = v_city.id
    and s.starts_at <= v_now
    and s.ends_at > v_now
    and (s.service_zone_id is null or s.service_zone_id = v_zone_id)
    and (s.vehicle_type_id is null or s.vehicle_type_id = p_vehicle_type_id)
  order by s.multiplier desc, s.starts_at desc, s.id
  limit 1;

  if found then
    v_surge_multiplier := v_surge.multiplier;
  end if;

  v_subtotal := round((v_core ->> 'subtotal')::numeric * v_surge_multiplier, 2);
  v_vat := round(v_subtotal * v_vat_rate, 2);
  v_total := round(v_subtotal + v_vat, 2);

  if v_cap is not null and v_total > v_cap then
    v_total := v_cap;
    v_subtotal := round(v_cap / (1 + v_vat_rate), 2);
    v_vat := round(v_cap - v_subtotal, 2);
    v_is_capped := true;
  end if;

  -- 8. Promotion validation and one-promo discount (Decision C).
  v_promo_object := jsonb_build_object(
    'promo_code_id', null,
    'code', null,
    'discount_type', null,
    'discount_value', null,
    'discount_amount', 0.00,
    'applied', false,
    'reason', null
  );

  if p_promo_code_id is not null then
    select * into v_promo
    from public.promo_codes
    where id = p_promo_code_id;

    if not found then
      raise exception 'promo code % not found', p_promo_code_id using errcode = 'P0002';
    end if;

    v_promo_valid := public.promo_code_valid(p_promo_code_id, p_customer_id, v_now);
    v_promo_reason := null;

    if not v_promo_valid then
      v_promo_reason := 'promo is expired, inactive, outside its country, or outside redemption limits';
    end if;

    if v_promo_valid and v_promo.currency_code is not null
       and v_promo.currency_code <> (v_core ->> 'currency_code')::char(3)
    then
      v_promo_valid := false;
      v_promo_reason := format(
        'promo currency %s does not match quote currency %s',
        btrim(v_promo.currency_code), btrim((v_core ->> 'currency_code')::text)
      );
    end if;

    if v_promo_valid
       and cardinality(v_promo.applicable_vehicle_type_ids) > 0
       and not (p_vehicle_type_id = any(v_promo.applicable_vehicle_type_ids))
    then
      v_promo_valid := false;
      v_promo_reason := 'promo does not apply to this vehicle type';
    end if;

    if v_promo_valid
       and cardinality(v_promo.applicable_city_ids) > 0
       and not (v_city.id = any(v_promo.applicable_city_ids))
    then
      v_promo_valid := false;
      v_promo_reason := 'promo does not apply to this city';
    end if;

    if v_promo_valid
       and cardinality(v_promo.applicable_cargo_type_ids) > 0
       and (p_cargo_type_id is null or not (p_cargo_type_id = any(v_promo.applicable_cargo_type_ids)))
    then
      v_promo_valid := false;
      v_promo_reason := 'promo does not apply to this cargo type';
    end if;

    if v_promo_valid and v_subtotal < v_promo.min_purchase_amount then
      v_promo_valid := false;
      v_promo_reason := format(
        'promo requires a minimum net subtotal of %s %s',
        v_promo.min_purchase_amount, btrim(v_promo.currency_code)
      );
    end if;

    -- Advanced eligibility rules are evaluated against the same now() clock.
    if v_promo_valid then
      for v_promo_rules in
        select * from public.promo_code_eligibility_rules
        where promo_code_id = p_promo_code_id
        order by rule_type, id
      loop
        if v_promo_rules.rule_type = 'first_job' then
          if exists (select 1 from public.jobs j where j.customer_id = p_customer_id) then
            v_promo_valid := false;
            v_promo_reason := 'promo is limited to a customer''s first job';
          end if;

        elsif v_promo_rules.rule_type = 'min_jobs_completed' then
          v_match_count := coalesce((v_promo_rules.rule_value ->> 'min_jobs')::integer, 0);
          if (
            select count(*) from public.jobs j
            where j.customer_id = p_customer_id and j.status = 'completed'
          ) < v_match_count then
            v_promo_valid := false;
            v_promo_reason := format(
              'promo requires at least %s completed jobs', v_match_count
            );
          end if;

        elsif v_promo_rules.rule_type = 'min_account_age_days' then
          v_match_count := coalesce((v_promo_rules.rule_value ->> 'min_days')::integer, 0);
          if not exists (
            select 1 from public.profiles p
            where p.id = p_customer_id
              and p.created_at <= v_now - make_interval(days => v_match_count)
          ) then
            v_promo_valid := false;
            v_promo_reason := format(
              'promo requires an account at least %s days old', v_match_count
            );
          end if;

        elsif v_promo_rules.rule_type = 'specific_zone' then
          if v_zone_id is null
             or coalesce(
                  (v_promo_rules.rule_value ->> 'zone_id')::uuid,
                  (v_promo_rules.rule_value ->> 'service_zone_id')::uuid
                ) is distinct from v_zone_id
          then
            v_promo_valid := false;
            v_promo_reason := 'promo is limited to a different service zone';
          end if;

        elsif v_promo_rules.rule_type = 'specific_day_of_week' then
          if extract(
               dow from (v_now at time zone v_city.timezone)
             )::integer <> coalesce((v_promo_rules.rule_value ->> 'day_of_week')::integer, -1)
          then
            v_promo_valid := false;
            v_promo_reason := 'promo is limited to a different day of week';
          end if;

        else
          v_promo_valid := false;
          v_promo_reason := format(
            'unsupported promo eligibility rule: %s', v_promo_rules.rule_type
          );
        end if;

        exit when not v_promo_valid;
      end loop;
    end if;

    if not v_promo_valid then
      raise exception 'promo code % is not valid: %', v_promo.code, v_promo_reason
        using errcode = '22023';
    end if;

    if v_promo.discount_type = 'flat_amount' then
      v_discount := least(v_promo.discount_value, v_subtotal);
    elsif v_promo.discount_type = 'percentage' then
      v_discount := round(v_subtotal * v_promo.discount_value / 100.0, 2);
    elsif v_promo.discount_type = 'capped_percentage' then
      v_discount := least(
        round(v_subtotal * v_promo.discount_value / 100.0, 2),
        coalesce(v_promo.max_discount_amount, v_subtotal)
      );
    elsif v_promo.discount_type = 'free_ride' then
      v_discount := v_subtotal;
    else
      raise exception 'unsupported promo discount type: %', v_promo.discount_type
        using errcode = '22023';
    end if;

    v_discount := round(least(greatest(v_discount, 0), v_subtotal), 2);

    -- VAT is charged on the discounted net. The regulated cap is a cap on the
    -- total, so a discount can only reduce the total.
    v_vat := round((v_subtotal - v_discount) * v_vat_rate, 2);
    v_total := round(v_subtotal - v_discount + v_vat, 2);

    v_promo_object := jsonb_build_object(
      'promo_code_id', v_promo.id,
      'code', v_promo.code,
      'discount_type', v_promo.discount_type,
      'discount_value', v_promo.discount_value,
      'discount_amount', v_discount,
      'applied', true,
      'reason', null
    );
  end if;

  -- 9. One transaction: request, quote, immutable snapshot.
  begin
    v_session_id := auth.jwt() ->> 'session_id';
  exception when others then
    v_session_id := null;
  end;

  insert into public.quote_requests (
    id, country_id, city_id, customer_id,
    pickup_location, pickup_address, destination_location, destination_address,
    vehicle_type_id, cargo_type_id, cargo_weight_kg, cargo_volume_m3,
    cargo_description, declared_value_tzs, cargo_photo_paths,
    scheduled_at, stop_count, waiting_minutes, requested_at, session_id, metadata,
    loading_help, unloading_help, equipment_ids, waypoints
  ) values (
    v_request_id, v_city.country_id, v_city.id, p_customer_id,
    p_pickup_location, p_pickup_address, p_destination_location, p_destination_address,
    p_vehicle_type_id, p_cargo_type_id, p_cargo_weight_kg, p_cargo_volume_m3,
    nullif(btrim(coalesce(p_cargo_description, '')), ''),
    p_declared_value_tzs, v_photo_paths,
    p_scheduled_at, v_stop_count, p_waiting_minutes, v_now, v_session_id,
    jsonb_build_object(
      'source', 'quote_calculate_and_persist',
      'engine', 'phase4-v2',
      'equipment_ids', to_jsonb(v_equipment_ids)
    ),
    v_loading_help, v_unloading_help, v_equipment_ids, v_waypoints
  );

  v_breakdown := jsonb_build_object(
    'quote_id', v_quote_id,
    'quote_request_id', v_request_id,
    'generated_at', v_now,
    'inputs', jsonb_build_object(
      'customer_id', p_customer_id,
      'pickup_location', extensions.ST_AsGeoJSON(p_pickup_location)::jsonb,
      'pickup_address', p_pickup_address,
      'destination_location', extensions.ST_AsGeoJSON(p_destination_location)::jsonb,
      'destination_address', p_destination_address,
      'vehicle_type_id', p_vehicle_type_id,
      'cargo_type_id', p_cargo_type_id,
      'cargo_weight_kg', p_cargo_weight_kg,
      'cargo_volume_m3', p_cargo_volume_m3,
      'cargo_description', nullif(btrim(coalesce(p_cargo_description, '')), ''),
      'declared_value_tzs', p_declared_value_tzs,
      'cargo_photo_paths', to_jsonb(v_photo_paths),
      'scheduled_at', p_scheduled_at,
      'stop_count', v_stop_count,
      'waypoints', v_waypoints,
      'loading_help', v_loading_help,
      'unloading_help', v_unloading_help,
      'waiting_minutes', p_waiting_minutes,
      'equipment_ids', to_jsonb(v_equipment_ids),
      'promo_code_id', p_promo_code_id,
      'distance_km_input', p_distance_km,
      'duration_min_input', p_duration_min
    ),
    'service', jsonb_build_object(
      'country_id', v_city.country_id,
      'city_id', v_city.id,
      'city_name', v_city.name,
      'timezone', v_city.timezone,
      'service_zone_id', v_zone_id
    ),
    'plan', jsonb_build_object(
      'pricing_plan_version_id', v_plan_version_id,
      'pricing_plan_id', v_plan.id,
      'plan_code', v_plan.code,
      'plan_name', v_plan.name,
      'version_number', v_version.version_number,
      'currency_code', v_version.currency_code,
      'regulated_tariff_id', v_version.regulated_tariff_id,
      'effective_from', v_version.effective_from,
      'published_at', v_version.published_at
    ),
    'calculation', v_core,
    'surge', jsonb_build_object(
      'surge_id', case when v_surge.id is null then null else v_surge.id end,
      'multiplier', v_surge_multiplier,
      'reason', case when v_surge.id is null then null else v_surge.reason end,
      'starts_at', case when v_surge.id is null then null else v_surge.starts_at end,
      'ends_at', case when v_surge.id is null then null else v_surge.ends_at end
    ),
    'promo', v_promo_object,
    'final', jsonb_build_object(
      'currency_code', (v_core ->> 'currency_code')::char(3),
      'subtotal', v_subtotal,
      'promo_discount', v_discount,
      'discounted_subtotal', round(v_subtotal - v_discount, 2),
      'vat', v_vat,
      'total', v_total,
      'is_capped', v_is_capped,
      'regulated_max_fare', v_cap,
      'vat_rate', v_vat_rate,
      'expires_at', v_now + interval '15 minutes'
    )
  );

  insert into public.quotes (
    id, quote_request_id, pricing_plan_version_id, currency_code,
    base_fare, distance_charge, time_charge, weight_surcharge, volume_surcharge,
    cargo_surcharge, equipment_surcharge, waiting_charge, multi_stop_charge,
    zone_multiplier, time_multiplier, surge_multiplier, promo_code_id,
    promo_discount, subtotal, vat, total, is_capped, regulated_max_fare,
    pricing_breakdown_snapshot, distance_km, estimated_duration_min, expires_at, created_at,
    loading_charge, unloading_charge
  ) values (
    v_quote_id, v_request_id, v_plan_version_id, (v_core ->> 'currency_code')::char(3),
    (v_core ->> 'base_fare')::numeric,
    (v_core ->> 'distance_charge')::numeric,
    (v_core ->> 'time_charge')::numeric,
    (v_core ->> 'weight_surcharge')::numeric,
    (v_core ->> 'volume_surcharge')::numeric,
    (v_core ->> 'cargo_surcharge')::numeric,
    (v_core ->> 'equipment_surcharge')::numeric,
    (v_core ->> 'waiting_charge')::numeric,
    (v_core ->> 'multi_stop_charge')::numeric,
    (v_core ->> 'zone_multiplier')::numeric,
    (v_core ->> 'time_multiplier')::numeric,
    v_surge_multiplier,
    p_promo_code_id,
    v_discount,
    v_subtotal,
    v_vat,
    v_total,
    v_is_capped,
    v_cap,
    v_breakdown,
    v_distance_km,
    v_duration_min,
    v_now + interval '15 minutes',
    v_now,
    (v_core ->> 'loading_charge')::numeric,
    (v_core ->> 'unloading_charge')::numeric
  );

  return v_quote_id;
end;
$$;

comment on function public.quote_calculate_and_persist(
  uuid, extensions.geography, text, extensions.geography, text,
  uuid, uuid, numeric, numeric, timestamptz, integer, integer,
  uuid[], uuid, numeric, numeric, text, numeric, text[], boolean, boolean, jsonb
) is
  'Authoritative quote function. Validates the caller, load, stops and equipment, resolves the plan, applies labour, surge, promo and the LATRA cap, persists the request and an immutable snapshot, and returns the quote id. Service role only: distance must come from a trusted route lookup.';

revoke all on function public.quote_calculate_and_persist(
  uuid, extensions.geography, text, extensions.geography, text,
  uuid, uuid, numeric, numeric, timestamptz, integer, integer,
  uuid[], uuid, numeric, numeric, text, numeric, text[], boolean, boolean, jsonb
) from public, anon, authenticated;
grant execute on function public.quote_calculate_and_persist(
  uuid, extensions.geography, text, extensions.geography, text,
  uuid, uuid, numeric, numeric, timestamptz, integer, integer,
  uuid[], uuid, numeric, numeric, text, numeric, text[], boolean, boolean, jsonb
) to service_role;

-- ----------------------------------------------------------------------------
-- 4. Ordered stops for every new multi-stop job
-- ----------------------------------------------------------------------------
create or replace function private.create_job_stops()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.quote_requests%rowtype;
  v_waypoint jsonb;
  v_sequence integer := 1;
begin
  select qr.* into v_request
  from public.quotes q
  join public.quote_requests qr on qr.id = q.quote_request_id
  where q.id = new.quote_id;

  -- Direct moves need no stop list; their pickup and dropoff are the job's.
  if not found
     or jsonb_array_length(v_request.waypoints) = 0
     or exists (select 1 from public.job_stops s where s.job_id = new.id)
  then
    return new;
  end if;

  insert into public.job_stops (job_id, stop_sequence, stop_type, location, address)
  values (new.id, v_sequence, 'pickup', v_request.pickup_location, v_request.pickup_address);

  for v_waypoint in
    select value from jsonb_array_elements(v_request.waypoints) with ordinality t(value, n)
    order by n
  loop
    v_sequence := v_sequence + 1;
    insert into public.job_stops (job_id, stop_sequence, stop_type, location, address)
    values (
      new.id, v_sequence, 'waypoint',
      extensions.ST_SetSRID(
        extensions.ST_MakePoint(
          (v_waypoint ->> 'lng')::double precision,
          (v_waypoint ->> 'lat')::double precision
        ),
        4326
      )::extensions.geography,
      btrim(v_waypoint ->> 'address')
    );
  end loop;

  insert into public.job_stops (job_id, stop_sequence, stop_type, location, address)
  values (
    new.id, v_sequence + 1, 'dropoff',
    v_request.destination_location, v_request.destination_address
  );

  return new;
end;
$$;

revoke all on function private.create_job_stops() from public, anon, authenticated;

drop trigger if exists trg_jobs_create_stops on public.jobs;
create trigger trg_jobs_create_stops
  after insert on public.jobs
  for each row execute function private.create_job_stops();

-- The driver completes each extra stop, in order, while in transit.
create or replace function public.job_stop_complete(p_stop_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_stop  public.job_stops%rowtype;
  v_job   public.jobs%rowtype;
begin
  select * into v_stop from public.job_stops where id = p_stop_id;
  if not found then
    raise exception 'stop % not found', p_stop_id using errcode = 'P0002';
  end if;

  select * into v_job from public.jobs where id = v_stop.job_id for update;

  if not (v_actor is not null and v_actor = v_job.driver_id) then
    raise exception 'only the assigned driver may complete a stop' using errcode = '42501';
  end if;

  if v_stop.stop_type <> 'waypoint' then
    raise exception 'pickup and dropoff are completed through the job status'
      using errcode = '23514';
  end if;

  if v_job.status <> 'in_transit' then
    raise exception 'start the trip before completing a stop' using errcode = '23514';
  end if;

  if v_stop.completed_at is not null then
    return;
  end if;

  if exists (
    select 1 from public.job_stops s
    where s.job_id = v_stop.job_id
      and s.stop_type = 'waypoint'
      and s.stop_sequence < v_stop.stop_sequence
      and s.completed_at is null
  ) then
    raise exception 'complete the earlier stops first' using errcode = '23514';
  end if;

  update public.job_stops
     set arrived_at = coalesce(arrived_at, now()),
         completed_at = now()
   where id = p_stop_id;

  insert into public.job_events (job_id, event_type, actor_id, details)
  values (
    v_stop.job_id, 'note', v_actor,
    jsonb_build_object(
      'kind', 'stop_completed',
      'stop_id', p_stop_id,
      'stop_sequence', v_stop.stop_sequence,
      'address', v_stop.address
    )
  );
end;
$$;

revoke all on function public.job_stop_complete(uuid) from public, anon;
grant execute on function public.job_stop_complete(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Pickup waiting terms, from the job's pricing plan version
-- ----------------------------------------------------------------------------
create or replace function private.job_waiting_terms(p_job_id uuid)
returns table (
  free_minutes integer,
  per_min_rate numeric,
  vat_rate numeric,
  currency_code char(3),
  prepaid_minutes integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce(br.waiting_free_minutes, private.pickup_free_wait_minutes()),
    coalesce(br.waiting_per_min_rate, 0),
    coalesce(br.vat_rate, 0),
    coalesce(br.currency_code, q.currency_code),
    -- Minutes already priced into the quote are not billed again.
    greatest(0, coalesce(qr.waiting_minutes, 0) - coalesce(br.waiting_free_minutes, 0))
  from public.jobs j
  join public.quotes q on q.id = j.quote_id
  join public.quote_requests qr on qr.id = q.quote_request_id
  left join public.pricing_plan_base_rates br
    on br.pricing_plan_version_id = q.pricing_plan_version_id
  where j.id = p_job_id;
$$;

revoke all on function private.job_waiting_terms(uuid) from public, anon, authenticated;

create or replace function private.job_free_wait_minutes(p_job_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select free_minutes from private.job_waiting_terms(p_job_id)),
    private.pickup_free_wait_minutes()
  );
$$;

revoke all on function private.job_free_wait_minutes(uuid) from public, anon, authenticated;

-- job_pickup_wait and job_report_customer_no_show use the plan's free window,
-- and the wait view also reports what waiting costs.
do $$
declare
  f regprocedure;
  definition text;
  old_free text := 'v_free    integer := private.pickup_free_wait_minutes();';
  new_free text := 'v_free    integer := private.job_free_wait_minutes(p_job_id);';
  old_now text := $old$    'server_now', now()
  );$old$;
  new_now text := $new$    'server_now', now(),
    'waiting_per_min_rate', (select t.per_min_rate from private.job_waiting_terms(p_job_id) t),
    'vat_rate', (select t.vat_rate from private.job_waiting_terms(p_job_id) t),
    'currency_code', (select t.currency_code from private.job_waiting_terms(p_job_id) t)
  );$new$;
begin
  foreach f in array array[
    'public.job_pickup_wait(uuid)'::regprocedure,
    'public.job_report_customer_no_show(uuid)'::regprocedure
  ] loop
    definition := pg_get_functiondef(f);
    if strpos(definition, old_free) = 0 then
      raise exception 'Unexpected pickup wait implementation: %', f;
    end if;
    definition := replace(definition, old_free, new_free);
    if f = 'public.job_pickup_wait(uuid)'::regprocedure then
      if strpos(definition, old_now) = 0 then
        raise exception 'Unexpected job_pickup_wait result shape';
      end if;
      definition := replace(definition, old_now, new_now);
    end if;
    execute definition;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 6. Job status side effects: waiting charge and stop bookkeeping
-- ----------------------------------------------------------------------------
create or replace function private.job_status_pricing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_terms    record;
  v_quote    public.quotes%rowtype;
  v_arrived  timestamptz;
  v_waited   integer;
  v_billable integer;
  v_base     numeric(14,2);
  v_new      numeric(14,2);
begin
  if new.status is not distinct from old.status then
    return new;
  end if;

  -- Waiting ends when the driver verifies the cargo.
  if old.status = 'arrived' and new.status = 'cargo_verified'
     and new.payment_status = 'pending'
     and not exists (select 1 from public.payments p where p.job_id = new.id)
  then
    select * into v_terms from private.job_waiting_terms(new.id);
    v_arrived := private.job_arrived_at(new.id);

    if v_terms.per_min_rate > 0 and v_arrived is not null then
      v_waited := floor(extract(epoch from (now() - v_arrived)) / 60.0)::integer;
      v_billable := greatest(0, v_waited - v_terms.free_minutes - v_terms.prepaid_minutes);

      if v_billable > 0 then
        select * into v_quote from public.quotes where id = new.quote_id;
        v_base := coalesce(new.final_amount, v_quote.total);
        v_new := round(v_base + v_billable * v_terms.per_min_rate * (1 + v_terms.vat_rate), 2);

        -- The regulated tariff caps the total fare, waiting included.
        if v_quote.regulated_max_fare is not null and v_new > v_quote.regulated_max_fare then
          v_new := greatest(v_base, v_quote.regulated_max_fare);
        end if;

        if v_new > v_base then
          new.final_amount := v_new;
          new.waiting_charge := new.waiting_charge + (v_new - v_base);
          new.waiting_minutes_billed := new.waiting_minutes_billed + v_billable;

          insert into public.job_events (job_id, event_type, actor_id, details)
          values (
            new.id, 'note', auth.uid(),
            jsonb_build_object(
              'kind', 'waiting_charge',
              'waited_minutes', v_waited,
              'free_minutes', v_terms.free_minutes,
              'billed_minutes', v_billable,
              'per_min_rate', v_terms.per_min_rate,
              'amount', v_new - v_base,
              'currency_code', v_terms.currency_code
            )
          );
        end if;
      end if;
    end if;
  end if;

  -- Every extra stop must be done before arriving at the destination.
  if new.status = 'arrived_destination' and exists (
    select 1 from public.job_stops s
    where s.job_id = new.id and s.stop_type = 'waypoint' and s.completed_at is null
  ) then
    raise exception 'complete every stop before arriving at the destination'
      using errcode = '23514';
  end if;

  if new.status = 'in_transit' then
    update public.job_stops
       set arrived_at = coalesce(arrived_at, now()), completed_at = coalesce(completed_at, now())
     where job_id = new.id and stop_type = 'pickup';
  elsif new.status = 'arrived_destination' then
    update public.job_stops
       set arrived_at = coalesce(arrived_at, now())
     where job_id = new.id and stop_type = 'dropoff';
  elsif new.status = 'delivered' then
    update public.job_stops
       set arrived_at = coalesce(arrived_at, now()), completed_at = coalesce(completed_at, now())
     where job_id = new.id and stop_type = 'dropoff';
  end if;

  return new;
end;
$$;

revoke all on function private.job_status_pricing() from public, anon, authenticated;

drop trigger if exists trg_jobs_status_pricing on public.jobs;
create trigger trg_jobs_status_pricing
  before update of status on public.jobs
  for each row execute function private.job_status_pricing();

-- ----------------------------------------------------------------------------
-- 7. Dispatch only to vehicles that carry the requested equipment
-- ----------------------------------------------------------------------------
create or replace function private.vehicle_has_job_equipment(p_vehicle_id uuid, p_job_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1
    from public.jobs j
    join public.quotes q on q.id = j.quote_id
    join public.quote_requests qr on qr.id = q.quote_request_id
    cross join lateral unnest(qr.equipment_ids) as e(id)
    where j.id = p_job_id
      and not exists (
        select 1 from public.vehicle_equipment ve
        where ve.vehicle_id = p_vehicle_id and ve.equipment_id = e.id
      )
  );
$$;

revoke all on function private.vehicle_has_job_equipment(uuid, uuid) from public, anon, authenticated;

do $$
declare
  f regprocedure := 'private.match_dispatch_core(uuid,numeric,integer,integer)'::regprocedure;
  definition text := pg_get_functiondef(f);
  old_filter text := $old$      and extensions.ST_DWithin(d.current_location, v_pickup, v_radius_m)
      and not exists (
        select 1 from public.job_offers o
        where o.job_id = p_job_id$old$;
  new_filter text := $new$      and extensions.ST_DWithin(d.current_location, v_pickup, v_radius_m)
      and private.vehicle_has_job_equipment(v.id, p_job_id)
      and not exists (
        select 1 from public.job_offers o
        where o.job_id = p_job_id$new$;
begin
  if strpos(definition, old_filter) = 0 then
    raise exception 'Unexpected dispatch implementation';
  end if;
  execute replace(definition, old_filter, new_filter);
end $$;

create or replace function public.admin_job_candidates(p_job uuid) returns table(id uuid,name text,registration text)
language sql stable security definer set search_path='' as $$
 select d.id,coalesce(p.full_name,p.display_name,d.id::text),v.registration_number
 from public.jobs j join public.cities c on c.id=j.city_id join public.quotes q on q.id=j.quote_id
 join public.quote_requests qr on qr.id=q.quote_request_id
 join public.drivers d on d.home_city_id=j.city_id and d.is_available and d.verification_status='verified'
 join public.profiles p on p.id=d.id and p.is_active
 join public.vehicles v on v.id=d.current_vehicle_id and v.vehicle_type_id=qr.vehicle_type_id and v.is_active and v.verification_status='verified'
 where j.id=p_job and j.status in ('quoted','requested','matched') and private.staff_scope('assign_drivers',c.country_id,c.id)
 and (d.current_fleet_id is null or exists(select from public.fleets f where f.id=d.current_fleet_id and f.is_active))
 and (v.primary_driver_id=d.id or exists(select from public.vehicle_assignments a where a.vehicle_id=v.id and a.driver_id=d.id and a.is_active and a.unassigned_at is null))
 and private.driver_active_job_count(d.id)=0
 and private.vehicle_has_job_equipment(v.id,j.id) order by 2,1
$$;

-- ----------------------------------------------------------------------------
-- 8. job_pay charges the job's fare, not the original quote
-- ----------------------------------------------------------------------------
do $$
declare
  f regprocedure := 'public.job_pay(uuid,uuid,uuid,text,text)'::regprocedure;
  definition text := pg_get_functiondef(f);
  old_amount text := $old$    v_quote.total, v_quote.currency_code, p_provider_reference,$old$;
  new_amount text := $new$    coalesce(v_job.final_amount, v_quote.total), v_quote.currency_code, p_provider_reference,$new$;
  old_final text := $old$         final_amount = v_quote.total,$old$;
  new_final text := $new$         final_amount = coalesce(final_amount, v_quote.total),$new$;
begin
  if strpos(definition, old_amount) = 0 or strpos(definition, old_final) = 0 then
    raise exception 'Unexpected job_pay implementation';
  end if;
  definition := replace(definition, old_amount, new_amount);
  execute replace(definition, old_final, new_final);
end $$;
