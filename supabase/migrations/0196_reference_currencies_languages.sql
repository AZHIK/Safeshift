-- ============================================================================
-- SafeShift — Migration 0196
-- Currencies and languages come from the ISO standards, not from typing.
--
-- The console takes countries (ISO 3166-1), currencies (ISO 4217) and
-- languages (ISO 639-1) from maintained reference data (countries-list,
-- countries-and-timezones and the runtime's CLDR data). Saving a country
-- adds its currency and language when they are not on the platform yet, so
-- the person setting up a country needs only manage_countries — not also
-- manage_localization. These two functions do that insert-if-missing; the
-- names and symbols they store are the reference data the console computed.
-- ============================================================================

create or replace function public.admin_ensure_currency(
  p_code text, p_name text, p_symbol text, p_decimal_places integer
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not public.has_permission('manage_countries') then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select id into v_id from public.currencies where code = upper(btrim(p_code));
  if v_id is not null then
    return v_id;
  end if;
  insert into public.currencies (code, name, symbol, decimal_places, is_active)
  values (upper(btrim(p_code)), btrim(p_name), btrim(p_symbol), p_decimal_places, true)
  on conflict (code) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.currencies where code = upper(btrim(p_code));
  else
    perform private.audit_admin_change('insert', 'currencies', v_id, null,
      jsonb_build_object('code', upper(btrim(p_code)), 'source', 'ISO 4217 reference data'));
  end if;
  return v_id;
end;
$$;

create or replace function public.admin_ensure_language(p_code text, p_name text, p_native_name text)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not (public.has_permission('manage_countries') or public.has_permission('manage_localization')) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select id into v_id from public.languages where code = lower(btrim(p_code));
  if v_id is not null then
    return v_id;
  end if;
  insert into public.languages (code, name, native_name, is_active)
  values (lower(btrim(p_code)), btrim(p_name), nullif(btrim(coalesce(p_native_name, '')), ''), true)
  on conflict (code) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.languages where code = lower(btrim(p_code));
  else
    perform private.audit_admin_change('insert', 'languages', v_id, null,
      jsonb_build_object('code', lower(btrim(p_code)), 'source', 'ISO 639-1 reference data'));
  end if;
  return v_id;
end;
$$;

revoke all on function public.admin_ensure_currency(text, text, text, integer) from public, anon;
revoke all on function public.admin_ensure_language(text, text, text) from public, anon;
grant execute on function public.admin_ensure_currency(text, text, text, integer) to authenticated;
grant execute on function public.admin_ensure_language(text, text, text) to authenticated;
