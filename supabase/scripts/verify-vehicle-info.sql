-- Verifies 0218_vehicle_info_before_first_online.sql, acting as drivers,
-- inside a transaction that is always rolled back.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/scripts/verify-vehicle-info.sql
--
-- Needs: an active city and vehicle type.

begin;

do $$
declare
  v_driver uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_city public.cities;
begin
  select * into v_city from public.cities where is_active limit 1;
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at, confirmation_token,
    recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change,
    phone_change_token, reauthentication_token)
  select '00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated',
         'verify-0218-' || substr(u::text, 1, 8) || '@example.com', now(), now(), '', '', '', '', '', '', '', ''
    from unnest(array[v_driver, v_other]) u;
  insert into public.drivers (id, country_id) values (v_driver, v_city.country_id), (v_other, v_city.country_id);
  insert into public.vehicles (country_id, owner_type, owner_profile_id, primary_driver_id, vehicle_type_id,
    registration_number, registration_country_id, capacity_kg, verification_status, created_at)
  select v_city.country_id, 'individual', v_driver, v_driver, t.id, x.plate, v_city.country_id, 1000,
         x.status::public.driver_verification_status, x.at
    from (select id from public.vehicle_types where is_active limit 1) t,
         (values ('T 0218 OLD', 'verified', now() - interval '2 days'),
                 ('T 0218 NEW', 'pending', now())) x(plate, status, at);
  perform set_config('t.driver', v_driver::text, true);
  perform set_config('t.other', v_other::text, true);
end $$;

create function pg_temp.plate(p_user text) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  return public.driver_vehicle_info() ->> 'registration_number';
end $$;

set local role authenticated;
do $$
begin
  if pg_temp.plate(current_setting('t.driver')) is distinct from 'T 0218 OLD' then
    raise exception 'CHECK 1: before going online the driver sees their approved vehicle';
  end if;
  if pg_temp.plate(current_setting('t.other')) is not null then
    raise exception 'CHECK 2: a driver without a vehicle sees none, not somebody else''s';
  end if;
end $$;
reset role;

update public.drivers set current_vehicle_id = (select id from public.vehicles where registration_number = 'T 0218 NEW')
 where id = current_setting('t.driver')::uuid;
set local role authenticated;
do $$
begin
  if pg_temp.plate(current_setting('t.driver')) is distinct from 'T 0218 NEW' then
    raise exception 'CHECK 3: the current vehicle wins';
  end if;
end $$;
reset role;

\echo 'VEHICLE INFO: ALL CHECKS PASSED'
rollback;
