-- ============================================================================
-- SafeShift — Migration 0208
-- Pricing: one complete form, deliberate activation, editing unused versions.
--
--   1. admin_create_pricing_plan_draft creates a plan together with a full
--      version 1 (rates, tiers, surcharges, multipliers, coverage) in one
--      transaction. The plan starts inactive and version 1 starts as an
--      unpublished draft: nothing prices bookings until an admin publishes
--      the version and then activates the plan.
--   2. admin_update_pricing_plan refuses to activate a plan that has no
--      published version still in force or scheduled.
--   3. admin_edit_unused_pricing_version edits a published version in place
--      as long as no quote has used it. Once a quote references the version,
--      it is immutable and changes go through a new draft, as before.
--   4. admin_pricing_version_usage tells the console which versions have
--      priced quotes.
--
-- admin_save_pricing_draft and the new functions share one writer,
-- private.write_pricing_version_rows, so every path saves the same fields.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Shared writer
-- ----------------------------------------------------------------------------
-- Replaces the version's notes, tariff and every child row. Callers check
-- permission, lock the version and decide whether it may change.
create or replace function private.write_pricing_version_rows(p_version_id uuid, p_draft jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rates jsonb := coalesce(p_draft -> 'base_rates', '{}'::jsonb);
  v_currency char(3);
begin
  if jsonb_typeof(p_draft) is distinct from 'object' then
    raise exception 'draft must be a JSON object' using errcode = '22023';
  end if;
  if jsonb_typeof(v_rates) is distinct from 'object'
     or not (v_rates ? 'base_fare' and v_rates ? 'per_km_rate' and v_rates ? 'per_min_rate') then
    raise exception 'base fare, per-km rate and per-minute rate are required' using errcode = '22004';
  end if;

  select currency_code into v_currency
    from public.pricing_plan_versions
   where id = p_version_id;

  update public.pricing_plan_versions
     set notes = nullif(btrim(coalesce(p_draft ->> 'notes', '')), ''),
         regulated_tariff_id = nullif(p_draft ->> 'regulated_tariff_id', '')::uuid
   where id = p_version_id;

  perform private.clear_pricing_version_rows(p_version_id);

  insert into public.pricing_plan_base_rates (
    pricing_plan_version_id, currency_code, base_fare, per_km_rate, per_min_rate,
    minimum_charge, loading_fee, unloading_fee, waiting_per_min_rate,
    waiting_free_minutes, multi_stop_fee, vat_rate
  ) values (
    p_version_id, v_currency,
    (v_rates ->> 'base_fare')::numeric,
    (v_rates ->> 'per_km_rate')::numeric,
    (v_rates ->> 'per_min_rate')::numeric,
    coalesce((v_rates ->> 'minimum_charge')::numeric, 0),
    coalesce((v_rates ->> 'loading_fee')::numeric, 0),
    coalesce((v_rates ->> 'unloading_fee')::numeric, 0),
    coalesce((v_rates ->> 'waiting_per_min_rate')::numeric, 0),
    coalesce((v_rates ->> 'waiting_free_minutes')::integer, 5),
    coalesce((v_rates ->> 'multi_stop_fee')::numeric, 0),
    coalesce((v_rates ->> 'vat_rate')::numeric, 0.18)
  );

  insert into public.pricing_distance_tiers (
    pricing_plan_version_id, currency_code, min_km, max_km, per_km_rate, display_order
  )
  select p_version_id, v_currency, t.min_km, t.max_km, t.per_km_rate, (e.ord - 1)::integer
  from jsonb_array_elements(coalesce(p_draft -> 'distance_tiers', '[]'::jsonb)) with ordinality e(value, ord)
  cross join lateral jsonb_to_record(e.value) as t(min_km numeric, max_km numeric, per_km_rate numeric);

  insert into public.pricing_weight_tiers (
    pricing_plan_version_id, currency_code, min_kg, max_kg, surcharge_type, surcharge_value, display_order
  )
  select p_version_id, v_currency, t.min_kg, t.max_kg, t.surcharge_type, t.surcharge_value, (e.ord - 1)::integer
  from jsonb_array_elements(coalesce(p_draft -> 'weight_tiers', '[]'::jsonb)) with ordinality e(value, ord)
  cross join lateral jsonb_to_record(e.value)
    as t(min_kg numeric, max_kg numeric, surcharge_type text, surcharge_value numeric);

  insert into public.pricing_volume_tiers (
    pricing_plan_version_id, currency_code, min_m3, max_m3, surcharge_type, surcharge_value, display_order
  )
  select p_version_id, v_currency, t.min_m3, t.max_m3, t.surcharge_type, t.surcharge_value, (e.ord - 1)::integer
  from jsonb_array_elements(coalesce(p_draft -> 'volume_tiers', '[]'::jsonb)) with ordinality e(value, ord)
  cross join lateral jsonb_to_record(e.value)
    as t(min_m3 numeric, max_m3 numeric, surcharge_type text, surcharge_value numeric);

  insert into public.pricing_cargo_surcharges (
    pricing_plan_version_id, cargo_type_id, currency_code, surcharge_type, surcharge_value
  )
  select p_version_id, t.cargo_type_id, v_currency, t.surcharge_type, t.surcharge_value
  from jsonb_to_recordset(coalesce(p_draft -> 'cargo_surcharges', '[]'::jsonb))
    as t(cargo_type_id uuid, surcharge_type text, surcharge_value numeric);

  insert into public.pricing_equipment_surcharges (
    pricing_plan_version_id, equipment_id, currency_code, surcharge_type, surcharge_value
  )
  select p_version_id, t.equipment_id, v_currency, t.surcharge_type, t.surcharge_value
  from jsonb_to_recordset(coalesce(p_draft -> 'equipment_surcharges', '[]'::jsonb))
    as t(equipment_id uuid, surcharge_type text, surcharge_value numeric);

  insert into public.pricing_time_multipliers (
    pricing_plan_version_id, name, days_of_week, start_time, end_time,
    timezone, multiplier, applies_to, priority, stacks
  )
  select p_version_id, t.name,
         array(select jsonb_array_elements_text(t.days_of_week)::smallint),
         t.start_time, t.end_time,
         coalesce(nullif(t.timezone, ''), 'Africa/Dar_es_Salaam'),
         t.multiplier,
         coalesce(nullif(t.applies_to, ''), 'subtotal'),
         coalesce(t.priority, 0),
         coalesce(t.stacks, false)
  from jsonb_to_recordset(coalesce(p_draft -> 'time_multipliers', '[]'::jsonb))
    as t(name text, days_of_week jsonb, start_time time, end_time time, timezone text,
         multiplier numeric, applies_to text, priority integer, stacks boolean);

  insert into public.pricing_zone_multipliers (pricing_plan_version_id, service_zone_id, multiplier, reason)
  select p_version_id, t.service_zone_id, t.multiplier, nullif(btrim(coalesce(t.reason, '')), '')
  from jsonb_to_recordset(coalesce(p_draft -> 'zone_multipliers', '[]'::jsonb))
    as t(service_zone_id uuid, multiplier numeric, reason text);

  insert into public.pricing_plan_zones (pricing_plan_version_id, service_zone_id, is_primary)
  select p_version_id, t.service_zone_id, coalesce(t.is_primary, false)
  from jsonb_to_recordset(coalesce(p_draft -> 'zones', '[]'::jsonb))
    as t(service_zone_id uuid, is_primary boolean);

  insert into public.pricing_plan_vehicle_types (pricing_plan_version_id, vehicle_type_id)
  select distinct p_version_id, v::uuid
  from jsonb_array_elements_text(coalesce(p_draft -> 'vehicle_type_ids', '[]'::jsonb)) v;
end;
$$;

revoke all on function private.write_pricing_version_rows(uuid, jsonb) from public, anon, authenticated;

-- Drafts keep their behaviour; they now use the shared writer.
create or replace function public.admin_save_pricing_draft(p_version_id uuid, p_draft jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_manage_pricing();
  perform private.lock_pricing_draft(p_version_id);
  perform private.write_pricing_version_rows(p_version_id, p_draft);
  return p_version_id;
end;
$$;

-- ----------------------------------------------------------------------------
-- 2. Usage
-- ----------------------------------------------------------------------------
create or replace function private.pricing_version_is_used(p_version_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.quotes q where q.pricing_plan_version_id = p_version_id
  );
$$;

revoke all on function private.pricing_version_is_used(uuid) from public, anon, authenticated;

create or replace function public.admin_pricing_version_usage(p_plan_id uuid)
returns table (version_id uuid, quote_count bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_manage_pricing();
  return query
    select v.id, count(q.id)
      from public.pricing_plan_versions v
      left join public.quotes q on q.pricing_plan_version_id = v.id
     where v.pricing_plan_id = p_plan_id
     group by v.id;
end;
$$;

comment on function public.admin_pricing_version_usage(uuid) is
  'Quote count per version of a plan. A published version with no quotes can still be edited in place.';

revoke all on function public.admin_pricing_version_usage(uuid) from public, anon;
grant execute on function public.admin_pricing_version_usage(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Immutability: let the in-place editor through for unused versions only
-- ----------------------------------------------------------------------------
create or replace function private.enforce_published_immutability()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_published timestamptz;
  v_version_id uuid;
  v_claim_role text := coalesce(auth.role(), '');
  v_is_service boolean;
  v_publishing boolean;
  v_editing uuid := nullif(current_setting('safeshift.edit_unused_version', true), '')::uuid;
begin
  v_is_service := v_claim_role = 'service_role'
                  or (v_claim_role = '' and current_user in ('postgres', 'supabase_admin', 'service_role'));
  v_publishing := coalesce(current_setting('safeshift.publish_context', true), '') = 'on';

  if tg_table_name = 'pricing_plan_versions' then
    if tg_op = 'DELETE' then
      if old.published_at is not null and not v_is_service then
        raise exception 'published pricing plan version % cannot be deleted', old.id
          using errcode = '42501';
      end if;
      return old;
    end if;

    if old.published_at is null then
      return new;
    end if;

    if v_is_service then
      return new;
    end if;

    if v_publishing
       and old.superseded_by_version_id is null
       and new.superseded_by_version_id is not null
       and new.effective_to is not null
       and new.id = old.id
       and new.pricing_plan_id = old.pricing_plan_id
       and new.version_number = old.version_number
       and new.currency_code = old.currency_code
       and new.effective_from = old.effective_from
       and new.published_at = old.published_at
       and new.published_by is not distinct from old.published_by
       and new.regulated_tariff_id is not distinct from old.regulated_tariff_id
       and new.notes is not distinct from old.notes
       and new.created_at = old.created_at
    then
      return new;
    end if;

    -- In-place edit of an unused version: only notes and tariff may change.
    -- Nested so the usage check runs only inside admin_edit_unused_pricing_version
    -- (plpgsql does not promise to short-circuit AND).
    if v_editing is not null and v_editing = old.id then
      if not private.pricing_version_is_used(old.id)
       and new.id = old.id
       and new.pricing_plan_id = old.pricing_plan_id
       and new.version_number = old.version_number
       and new.currency_code = old.currency_code
       and new.effective_from = old.effective_from
       and new.effective_to is not distinct from old.effective_to
       and new.published_at = old.published_at
       and new.published_by is not distinct from old.published_by
       and new.superseded_by_version_id is not distinct from old.superseded_by_version_id
       and new.created_at = old.created_at
      then
        return new;
      end if;
    end if;

    raise exception 'published pricing plan version % is immutable', old.id
      using errcode = '42501';
  end if;

  v_version_id := coalesce(
    (to_jsonb(new) ->> 'pricing_plan_version_id')::uuid,
    (to_jsonb(old) ->> 'pricing_plan_version_id')::uuid
  );

  select v.published_at into v_published
    from public.pricing_plan_versions v
   where v.id = v_version_id;

  if v_published is not null and not v_is_service then
    if v_editing is null
       or v_editing <> v_version_id
       or private.pricing_version_is_used(v_version_id)
    then
      raise exception '% rows of published version % are immutable', tg_table_name, v_version_id
        using errcode = '42501';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Edit an unused published version in place
-- ----------------------------------------------------------------------------
create or replace function public.admin_edit_unused_pricing_version(
  p_version_id uuid,
  p_draft jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_version public.pricing_plan_versions%rowtype;
begin
  perform private.require_manage_pricing();

  select * into v_version
    from public.pricing_plan_versions
   where id = p_version_id
   for update;
  if not found then
    raise exception 'pricing plan version % not found', p_version_id using errcode = 'P0002';
  end if;
  if v_version.published_at is null then
    raise exception 'version % is a draft; save it as a draft instead', v_version.version_number
      using errcode = '22023';
  end if;
  if v_version.effective_to is not null and v_version.effective_to <= clock_timestamp() then
    raise exception 'version % has been replaced and cannot be edited', v_version.version_number
      using errcode = '42501';
  end if;
  if private.pricing_version_is_used(p_version_id) then
    raise exception 'version % has priced quotes, so it is kept as it is; create a draft to change rates',
      v_version.version_number
      using errcode = '42501';
  end if;

  perform set_config('safeshift.edit_unused_version', p_version_id::text, true);
  perform private.write_pricing_version_rows(p_version_id, p_draft);
  perform set_config('safeshift.edit_unused_version', '', true);
  return p_version_id;
end;
$$;

comment on function public.admin_edit_unused_pricing_version(uuid, jsonb) is
  'Replaces the rates of a published version that has not priced any quote. Used versions stay immutable.';

revoke all on function public.admin_edit_unused_pricing_version(uuid, jsonb) from public, anon;
grant execute on function public.admin_edit_unused_pricing_version(uuid, jsonb)
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Create a plan from one complete form
-- ----------------------------------------------------------------------------
-- p_plan: { country_id, city_id, vehicle_type_id, code, name, description,
--           currency_code }
-- p_draft: the same shape admin_save_pricing_draft takes.
-- Returns { plan_id, version_id }. The plan is inactive; version 1 is a draft.
create or replace function public.admin_create_pricing_plan_draft(p_plan jsonb, p_draft jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan_id uuid := gen_random_uuid();
  v_version_id uuid := gen_random_uuid();
  v_country_id uuid := nullif(p_plan ->> 'country_id', '')::uuid;
  v_city_id uuid := nullif(p_plan ->> 'city_id', '')::uuid;
  v_vehicle_type_id uuid := nullif(p_plan ->> 'vehicle_type_id', '')::uuid;
  v_code text := lower(btrim(coalesce(p_plan ->> 'code', '')));
  v_name text := btrim(coalesce(p_plan ->> 'name', ''));
  v_currency text := upper(btrim(coalesce(nullif(p_plan ->> 'currency_code', ''), 'TZS')));
  v_city_country uuid;
  v_vehicle_country uuid;
begin
  perform private.require_manage_pricing();

  if jsonb_typeof(p_plan) is distinct from 'object' then
    raise exception 'plan must be a JSON object' using errcode = '22023';
  end if;
  if v_country_id is null or v_city_id is null or v_vehicle_type_id is null then
    raise exception 'country, city and vehicle type are required' using errcode = '22004';
  end if;
  if v_code = '' then
    raise exception 'code is required' using errcode = '22004';
  end if;
  if v_name = '' then
    raise exception 'name is required' using errcode = '22004';
  end if;
  if v_currency !~ '^[A-Z]{3}$' then
    raise exception 'currency must be a three-letter code' using errcode = '22023';
  end if;

  select c.country_id into v_city_country from public.cities c where c.id = v_city_id;
  if v_city_country is null then
    raise exception 'city % does not exist', v_city_id using errcode = '23503';
  end if;
  if v_city_country <> v_country_id then
    raise exception 'city does not belong to the selected country' using errcode = '23514';
  end if;

  select vt.country_id into v_vehicle_country from public.vehicle_types vt where vt.id = v_vehicle_type_id;
  if not found then
    raise exception 'vehicle type % does not exist', v_vehicle_type_id using errcode = '23503';
  end if;
  if v_vehicle_country is not null and v_vehicle_country <> v_country_id then
    raise exception 'vehicle type does not belong to the selected country' using errcode = '23514';
  end if;

  insert into public.pricing_plans (
    id, country_id, city_id, service_zone_id, vehicle_type_id, code, name, description, is_active
  ) values (
    v_plan_id, v_country_id, v_city_id, null, v_vehicle_type_id, v_code, v_name,
    nullif(btrim(coalesce(p_plan ->> 'description', '')), ''), false
  );

  insert into public.pricing_plan_versions (
    id, pricing_plan_id, version_number, currency_code, effective_from
  ) values (
    v_version_id, v_plan_id, 1, v_currency, now()
  );

  perform private.write_pricing_version_rows(v_version_id, p_draft);

  return jsonb_build_object('plan_id', v_plan_id, 'version_id', v_version_id);
end;
$$;

comment on function public.admin_create_pricing_plan_draft(jsonb, jsonb) is
  'Creates an inactive plan with a complete version 1 draft. Publishing and activation are separate steps.';

revoke all on function public.admin_create_pricing_plan_draft(jsonb, jsonb) from public, anon;
grant execute on function public.admin_create_pricing_plan_draft(jsonb, jsonb)
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Activation needs a published version
-- ----------------------------------------------------------------------------
create or replace function public.admin_update_pricing_plan(
  p_plan_id uuid,
  p_name text,
  p_description text default null,
  p_is_active boolean default true
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_was_active boolean;
begin
  perform private.require_manage_pricing();

  if p_name is null or btrim(p_name) = '' then
    raise exception 'name is required' using errcode = '22004';
  end if;

  select is_active into v_was_active
    from public.pricing_plans
   where id = p_plan_id
   for update;
  if not found then
    raise exception 'pricing plan % not found', p_plan_id using errcode = 'P0002';
  end if;

  if coalesce(p_is_active, true) and not v_was_active and not exists (
    select 1 from public.pricing_plan_versions v
     where v.pricing_plan_id = p_plan_id
       and v.published_at is not null
       and (v.effective_to is null or v.effective_to > clock_timestamp())
  ) then
    raise exception 'publish a version of this plan before activating it' using errcode = '22023';
  end if;

  update public.pricing_plans
     set name = btrim(p_name),
         description = nullif(btrim(coalesce(p_description, '')), ''),
         is_active = coalesce(p_is_active, true)
   where id = p_plan_id;

  return p_plan_id;
end;
$$;
