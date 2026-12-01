-- ============================================================================
-- SafeShift — Migration 0188
-- Fleet registration numbers are generated, not typed.
--
-- Every new fleet gets the next number of the form FLT-<year>-<00001>, from
-- a sequence, whichever way it is created (the console's Add fleet, the
-- record editor, an import). Existing fleets keep their numbers; fleets
-- without one are numbered now. admin_onboard_fleet keeps its signature so
-- callers do not break, but ignores the registration it is given.
-- ============================================================================

create sequence if not exists public.fleet_registration_seq;

create or replace function private.format_fleet_registration(p_number bigint)
returns text
language sql
stable
set search_path = ''
as $$
  select 'FLT-' || to_char(now() at time zone 'Africa/Dar_es_Salaam', 'YYYY') || '-' || lpad(p_number::text, 5, '0');
$$;

create or replace function private.next_fleet_registration()
returns text
language sql
volatile
security definer
set search_path = ''
as $$
  select private.format_fleet_registration(nextval('public.fleet_registration_seq'));
$$;

revoke all on function private.next_fleet_registration() from public, anon, authenticated;
revoke all on function private.format_fleet_registration(bigint) from public, anon, authenticated;
revoke all on sequence public.fleet_registration_seq from public, anon, authenticated;

-- Fleets created before this migration without a number get one, oldest first.
update public.fleets f
   set registration_number = private.next_fleet_registration()
  from (select id from public.fleets
         where registration_number is null or btrim(registration_number) = ''
         order by created_at, id) o
 where f.id = o.id;

alter table public.fleets alter column registration_number set default private.next_fleet_registration();

-- Generated numbers are unique. Numbers typed before this migration are left
-- as they were, even if two fleets share one.
create unique index if not exists fleets_generated_registration_key
  on public.fleets (registration_number)
  where registration_number like 'FLT-%';

-- The number is the database's: a raw write (record editor) or an update
-- through the API cannot change it once set.
create or replace function private.fleets_keep_registration()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_default text;
begin
  if tg_op = 'INSERT' then
    -- Keep the number the column default has just taken; replace anything
    -- typed in, so every new fleet is numbered by the sequence.
    begin
      v_default := private.format_fleet_registration(currval('public.fleet_registration_seq'));
    exception when object_not_in_prerequisite_state then
      v_default := null;
    end;
    if new.registration_number is distinct from v_default then
      new.registration_number := private.next_fleet_registration();
    end if;
  elsif new.registration_number is distinct from old.registration_number then
    new.registration_number := old.registration_number;
  end if;
  return new;
end;
$$;

revoke all on function private.fleets_keep_registration() from public, anon, authenticated;

drop trigger if exists trg_fleets_keep_registration on public.fleets;
create trigger trg_fleets_keep_registration
  before insert or update of registration_number on public.fleets
  for each row execute function private.fleets_keep_registration();

-- Same signature as migration 0178; p_registration is ignored now.
create or replace function public.admin_onboard_fleet(p_id uuid, p_city uuid, p_name text, p_owner uuid, p_registration text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.cities;
begin
  select * into strict c from public.cities where id = p_city and is_active;
  if not coalesce(private.staff_scope('manage_fleets', c.country_id, c.id), false) then
    raise insufficient_privilege;
  end if;
  if length(trim(coalesce(p_name, ''))) not between 1 and 160
     or not exists (select from public.profiles where id = p_owner and is_active and default_country_id = c.country_id) then
    raise exception 'Check the fleet name and the owner''s country';
  end if;
  insert into public.fleets (id, country_id, primary_city_id, name, owner_profile_id)
  values (p_id, c.country_id, c.id, trim(p_name), p_owner)
  on conflict (id) do nothing;
  if not found then
    -- A repeated request for the same fleet: fine if it is the same fleet.
    if not exists (select from public.fleets where id = p_id and country_id = c.country_id and owner_profile_id = p_owner) then
      raise exception 'Request conflict';
    end if;
    return p_id;
  end if;
  perform private.audit_admin_change('admin_override', 'fleets', p_id, null,
    jsonb_build_object('operation', 'onboard', 'owner', p_owner,
      'registration_number', (select registration_number from public.fleets where id = p_id)));
  return p_id;
end;
$$;

revoke all on function public.admin_onboard_fleet(uuid, uuid, text, uuid, text) from public, anon;
grant execute on function public.admin_onboard_fleet(uuid, uuid, text, uuid, text) to authenticated;
