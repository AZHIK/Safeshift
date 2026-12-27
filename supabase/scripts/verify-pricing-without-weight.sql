-- Verifies 0220_pricing_without_weight_volume.sql inside a transaction that
-- is always rolled back: the same trip costs the same whatever its weight
-- or volume, even on a pricing version that has weight and volume tiers.
--
--   docker exec -i supabase_db_safeshift psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 < supabase/scripts/verify-pricing-without-weight.sql
--
-- Needs: a pricing plan version with a base rate.

begin;

do $$
declare
  v_version uuid;
  v_plain   jsonb;
  v_heavy   jsonb;
  v_bulky   jsonb;
begin
  select b.pricing_plan_version_id into v_version
    from public.pricing_plan_base_rates b
   order by exists (
     select 1 from public.pricing_weight_tiers w
      where w.pricing_plan_version_id = b.pricing_plan_version_id
   ) desc
   limit 1;
  if v_version is null then
    raise exception 'needs a pricing plan version with a base rate';
  end if;

  -- Tiers that would change the price if weight or volume still counted.
  alter table public.pricing_weight_tiers disable trigger user;
  alter table public.pricing_volume_tiers disable trigger user;
  insert into public.pricing_weight_tiers (pricing_plan_version_id, currency_code, min_kg, max_kg, surcharge_type, surcharge_value)
    values (v_version, 'TZS', 900000, null, 'flat_fee', 99999);
  insert into public.pricing_volume_tiers (pricing_plan_version_id, currency_code, min_m3, max_m3, surcharge_type, surcharge_value)
    values (v_version, 'TZS', 900, null, 'flat_fee', 99999);

  v_plain := private.quote_calculate_core(v_version, 12, 30, null, null, null, '{}', null, 0, 2, now());
  v_heavy := private.quote_calculate_core(v_version, 12, 30, 950000, null, null, '{}', null, 0, 2, now());
  v_bulky := private.quote_calculate_core(v_version, 12, 30, null, 950, null, '{}', null, 0, 2, now());

  if (v_heavy ->> 'total') is distinct from (v_plain ->> 'total') then
    raise exception 'CHECK 1 FAIL: weight changed the price (% vs %)', v_heavy ->> 'total', v_plain ->> 'total';
  end if;
  if (v_bulky ->> 'total') is distinct from (v_plain ->> 'total') then
    raise exception 'CHECK 2 FAIL: volume changed the price (% vs %)', v_bulky ->> 'total', v_plain ->> 'total';
  end if;
  if (v_heavy ->> 'weight_surcharge')::numeric <> 0 or (v_bulky ->> 'volume_surcharge')::numeric <> 0 then
    raise exception 'CHECK 3 FAIL: a weight or volume surcharge was charged';
  end if;
  if v_heavy -> 'breakdown_details' ? 'weight_tier' or v_heavy ? 'weight_kg' then
    raise exception 'CHECK 4 FAIL: the breakdown still reports weight';
  end if;

  if (public.quote_preview(v_version, 12, 30, 950000, 950, null, null, null, now()) ->> 'total')
     is distinct from (v_plain ->> 'total') then
    raise exception 'CHECK 5 FAIL: the console preview disagrees with real pricing';
  end if;

  raise notice 'PRICING WITHOUT WEIGHT VERIFICATION: 5 PASS, 0 FAIL';
end $$;

rollback;
