-- ============================================================================
-- SafeShift — Migration 0209
-- A quoted load must also meet the vehicle type's minimum weight.
--
-- quote_calculate_and_persist already refused a load heavier than
-- vehicle_types.capacity_kg_max. It now also refuses one lighter than
-- capacity_kg_min, so a 5 kg parcel cannot be booked on a truck meant for
-- loads of a tonne or more. The customer app hides such vehicles; this makes
-- the server agree. Volume is unchanged. Every booking path, including
-- switching vehicle (cancel, then quote again), goes through this function.
--
-- The body is the definition from migration 0201 with only the minimum check
-- added. CREATE OR REPLACE keeps the existing grants.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.quote_calculate_and_persist(p_customer_id uuid, p_pickup_location geography, p_pickup_address text, p_destination_location geography, p_destination_address text, p_vehicle_type_id uuid, p_cargo_type_id uuid, p_cargo_weight_kg numeric DEFAULT NULL::numeric, p_cargo_volume_m3 numeric DEFAULT NULL::numeric, p_scheduled_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_stop_count integer DEFAULT 2, p_waiting_minutes integer DEFAULT 0, p_equipment_ids uuid[] DEFAULT '{}'::uuid[], p_promo_code_id uuid DEFAULT NULL::uuid, p_distance_km numeric DEFAULT NULL::numeric, p_duration_min numeric DEFAULT NULL::numeric, p_cargo_description text DEFAULT NULL::text, p_declared_value_tzs numeric DEFAULT NULL::numeric, p_cargo_photo_paths text[] DEFAULT '{}'::text[], p_loading_help boolean DEFAULT false, p_unloading_help boolean DEFAULT false, p_waypoints jsonb DEFAULT '[]'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  -- 3. Load must fit the vehicle that was quoted: its weight must lie within
  --    the vehicle type's range, both ends included.
  if p_cargo_weight_kg is not null and p_cargo_weight_kg > v_vehicle.capacity_kg_max then
    raise exception 'This load weighs % kg but a % carries at most % kg. Choose a larger vehicle.',
      round(p_cargo_weight_kg, 1), v_vehicle.name, round(v_vehicle.capacity_kg_max, 0)
      using errcode = '22023';
  end if;
  if p_cargo_weight_kg is not null and p_cargo_weight_kg < v_vehicle.capacity_kg_min then
    raise exception 'This load weighs % kg but a % is for loads of at least % kg. Choose a smaller vehicle.',
      round(p_cargo_weight_kg, 1), v_vehicle.name, round(v_vehicle.capacity_kg_min, 0)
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
$function$;
