-- Verifies 0217_approval_verifies_documents.sql, acting as staff, inside a
-- transaction that is always rolled back.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/scripts/verify-approval-verifies-documents.sql
--
-- Needs: an active city and vehicle type, and the document types of 0213.

begin;

do $$
declare
  v_driver uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_city public.cities;
  v_vehicle uuid;
begin
  select * into v_city from public.cities where is_active limit 1;
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at, confirmation_token,
    recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change,
    phone_change_token, reauthentication_token)
  select '00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated',
         'verify-0217-' || substr(u::text, 1, 8) || '@example.com', now(), now(), '', '', '', '', '', '', '', ''
    from unnest(array[v_driver, v_admin]) u;
  update public.profiles set primary_role = 'driver', default_country_id = v_city.country_id,
         full_name = 'Verify Driver', avatar_url = 'a.jpg', terms_accepted_at = now(), privacy_accepted_at = now()
   where id = v_driver;
  update public.profiles set primary_role = 'admin' where id = v_admin;
  insert into public.admin_roles (profile_id, role_name, is_active) values (v_admin, 'super_admin', true);
  insert into public.drivers (id, country_id, home_city_id, licence_number, licence_expiry)
  values (v_driver, v_city.country_id, v_city.id, 'LIC-1', current_date + 30);
  insert into public.vehicles (country_id, owner_type, owner_profile_id, primary_driver_id, vehicle_type_id,
    registration_number, registration_country_id, capacity_kg, color, year, photo_urls)
  select v_city.country_id, 'individual', v_driver, v_driver, t.id, 'T 0217 AAA', v_city.country_id, 1000, 'White', 2015, '{a.jpg}'
    from public.vehicle_types t where t.is_active limit 1
  returning id into v_vehicle;

  -- Everything required, plus a replaced driver document.
  insert into public.driver_documents (driver_id, document_type_id, document_number, file_path, expires_at)
  select v_driver, r.id, 'N', v_driver || '/1.jpg', current_date + 30
    from public.document_requirements('driver', v_city.country_id) r where r.is_required;
  insert into public.driver_documents (driver_id, document_type_id, document_number, file_path, is_current)
  select v_driver, document_type_id, 'REPLACED', v_driver || '/0.jpg', false
    from public.driver_documents where driver_id = v_driver limit 1;
  insert into public.vehicle_documents (vehicle_id, document_type_id, document_number, file_path, expires_at)
  select v_vehicle, r.id, 'N', v_vehicle || '/1.jpg', current_date + 30
    from public.document_requirements('vehicle', v_city.country_id) r where r.is_required;

  perform set_config('t.driver', v_driver::text, true);
  perform set_config('t.admin', v_admin::text, true);
  perform set_config('t.vehicle', v_vehicle::text, true);
end $$;

-- One request at a time, so each approval is seen to touch only its own side.
insert into public.verification_requests (request_type, driver_id, requested_by, status, priority)
values ('driver_verification', current_setting('t.driver')::uuid, current_setting('t.driver')::uuid, 'pending', 'normal');
insert into public.verification_requests (request_type, vehicle_id, requested_by, status, priority)
values ('vehicle_verification', current_setting('t.vehicle')::uuid, current_setting('t.driver')::uuid, 'pending', 'normal');
select null from set_config('t.driver_request', (select id::text from public.verification_requests where driver_id = current_setting('t.driver')::uuid), true);
select null from set_config('t.vehicle_request', (select id::text from public.verification_requests where vehicle_id = current_setting('t.vehicle')::uuid), true);

set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.admin'), 'role', 'authenticated', 'aal', 'aal2')::text, true);
select public.admin_approve_verification(current_setting('t.driver_request')::uuid);
reset role;
do $$
declare
  v_driver uuid := current_setting('t.driver')::uuid;
  v_vehicle uuid := current_setting('t.vehicle')::uuid;
begin
  if not exists (select 1 from public.driver_documents where driver_id = v_driver and is_current)
     or exists (select 1 from public.driver_documents where driver_id = v_driver and is_current
                 and (verification_status <> 'verified' or verified_at is null
                      or verified_by is distinct from current_setting('t.admin')::uuid)) then
    raise exception 'CHECK 1: approving a driver approves their documents';
  end if;
  if (select verification_status from public.driver_documents where driver_id = v_driver and not is_current) <> 'pending' then
    raise exception 'CHECK 1: a replaced document is left as it was';
  end if;
  if exists (select 1 from public.vehicle_documents where vehicle_id = v_vehicle and verification_status <> 'pending') then
    raise exception 'CHECK 1: the vehicle has its own decision';
  end if;
end $$;

set local role authenticated;
select public.admin_approve_verification(current_setting('t.vehicle_request')::uuid);
reset role;
do $$
begin
  if not exists (select 1 from public.vehicle_documents where vehicle_id = current_setting('t.vehicle')::uuid)
     or exists (select 1 from public.vehicle_documents where vehicle_id = current_setting('t.vehicle')::uuid
                 and verification_status <> 'verified') then
    raise exception 'CHECK 2: approving a vehicle approves its documents';
  end if;
end $$;

\echo 'APPROVAL VERIFIES DOCUMENTS: ALL CHECKS PASSED'
rollback;
