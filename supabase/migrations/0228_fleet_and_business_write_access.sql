-- 0228_fleet_and_business_write_access.sql
--
-- A fleet owner could change any column of their own fleet through the API,
-- including commission_rate_override: one request set SafeShift's commission
-- on every job of the fleet to 0%, or marked the fleet verified. No app writes
-- this table directly; owners use fleet_update_profile() and staff use the
-- admin functions, which check and audit each change.
revoke insert, update on public.fleets from authenticated;

-- A new business account could be created already verified, with any credit
-- limit or balance. Only the columns on the registration form stay writable
-- (later changes are already guarded by protect_business_privileged_fields).
revoke insert on public.business_accounts from authenticated;
grant insert (
  country_id, city_id, legal_name, trading_name, registration_number, tax_id,
  industry, contact_email, contact_phone, created_by
) on public.business_accounts to authenticated;

-- Fare additions are worked out by the database; a booking cannot start with
-- its own (0201).
create or replace function private.job_charges_start_at_zero()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.waiting_charge := 0;
    new.waiting_minutes_billed := 0;
  end if;
  return new;
end;
$$;

revoke all on function private.job_charges_start_at_zero() from public, anon, authenticated;

create trigger trg_jobs_charges_start_at_zero
  before insert on public.jobs
  for each row execute function private.job_charges_start_at_zero();
