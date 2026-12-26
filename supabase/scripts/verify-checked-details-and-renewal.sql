-- Verifies 0214_lock_checked_details_and_document_renewal.sql, acting as a
-- driver and a fleet owner, inside a transaction that is always rolled back.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/scripts/verify-checked-details-and-renewal.sql
--
-- Needs: an active city and vehicle type, and the document types of 0213.

begin;

do $$
declare
  v_driver uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_city public.cities;
  v_vehicle uuid;
  v_fleet uuid;
  v_make uuid;
begin
  select * into v_city from public.cities where is_active limit 1;
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at, confirmation_token,
    recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change,
    phone_change_token, reauthentication_token)
  select '00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated',
         'verify-0214-' || substr(u::text, 1, 8) || '@example.com', now(), now(), '', '', '', '', '', '', '', ''
    from unnest(array[v_driver, v_owner]) u;
  update public.profiles set primary_role = 'driver', default_country_id = v_city.country_id where id = v_driver;
  update public.profiles set primary_role = 'fleet_owner', default_country_id = v_city.country_id where id = v_owner;
  insert into public.admin_roles (profile_id, role_name, country_id, is_active)
  values (v_owner, 'fleet_owner', v_city.country_id, true);
  insert into public.drivers (id, country_id, licence_number, licence_expiry)
  values (v_driver, v_city.country_id, 'LIC-1', current_date + 30);
  insert into public.vehicle_makes (name) values ('Verify 0214') returning id into v_make;
  insert into public.vehicles (country_id, owner_type, owner_profile_id, primary_driver_id, vehicle_type_id,
    registration_number, registration_country_id, capacity_kg, color)
  select v_city.country_id, 'individual', v_driver, v_driver, t.id, 'T 0214 AAA', v_city.country_id, 1000, 'White'
    from public.vehicle_types t where t.is_active limit 1
  returning id into v_vehicle;
  insert into public.driver_documents (driver_id, document_type_id, document_number, file_path)
  select v_driver, id, 'OLD', v_driver || '/old.jpg' from public.document_types
   where code in ('driving_licence', 'national_id') and country_id is null;
  insert into public.vehicle_documents (vehicle_id, document_type_id, document_number, file_path)
  select v_vehicle, id, 'OLD', v_vehicle || '/old.jpg' from public.document_types
   where code = 'insurance_certificate' and country_id is null;
  insert into public.fleets (country_id, primary_city_id, name, owner_profile_id)
  values (v_city.country_id, v_city.id, 'Verify 0214', v_owner) returning id into v_fleet;

  perform set_config('t.driver', v_driver::text, true);
  perform set_config('t.owner', v_owner::text, true);
  perform set_config('t.vehicle', v_vehicle::text, true);
  perform set_config('t.fleet', v_fleet::text, true);
  perform set_config('t.make', v_make::text, true);
end $$;

-- Runs a statement and says whether it was refused for lack of permission.
create function pg_temp.refused(p_sql text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when insufficient_privilege then
  return true;
end $$;

-- 1. Before any decision the driver can correct everything.
set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.driver'), 'role', 'authenticated')::text, true);
do $$
declare
  v_driver uuid := current_setting('t.driver')::uuid;
  v_vehicle uuid := current_setting('t.vehicle')::uuid;
begin
  if pg_temp.refused(format('update public.drivers set licence_number = ''LIC-2'' where id = %L', v_driver))
     or pg_temp.refused(format('update public.vehicles set color = ''Blue'' where id = %L', v_vehicle))
     or pg_temp.refused(format('update public.driver_documents set document_number = ''X'' where driver_id = %L', v_driver))
     or pg_temp.refused(format('update public.vehicle_documents set document_number = ''X'' where vehicle_id = %L', v_vehicle)) then
    raise exception 'CHECK 1: a pending driver must be able to correct their details';
  end if;
  if not pg_temp.refused(format(
       'insert into public.vehicles (country_id, owner_type, owner_profile_id, vehicle_type_id, registration_number, registration_country_id, capacity_kg, verification_status)
        select country_id, owner_type, owner_profile_id, vehicle_type_id, ''T 0214 BBB'', registration_country_id, 1, ''verified'' from public.vehicles where id = %L', v_vehicle)) then
    raise exception 'CHECK 1: an owner must not add a vehicle already marked verified';
  end if;
  if not pg_temp.refused(format(
       'insert into public.driver_documents (driver_id, document_type_id, file_path, verification_status, is_current)
        select driver_id, document_type_id, file_path, ''verified'', false from public.driver_documents where driver_id = %L limit 1', v_driver)) then
    raise exception 'CHECK 1: a driver must not add a document already marked verified';
  end if;
end $$;

-- 2. Vehicle approved, driver still pending: papers stay open, details do not.
reset role;
select null from set_config('request.jwt.claims', '', true);
update public.vehicles set verification_status = 'verified' where id = current_setting('t.vehicle')::uuid;
set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.driver'), 'role', 'authenticated')::text, true);
do $$
declare
  v_vehicle uuid := current_setting('t.vehicle')::uuid;
begin
  if pg_temp.refused(format('update public.vehicle_documents set document_number = ''Y'' where vehicle_id = %L', v_vehicle)) then
    raise exception 'CHECK 2: a pending driver still completes the papers of an approved vehicle';
  end if;
  if not pg_temp.refused(format('update public.vehicles set registration_number = ''T 0214 ZZZ'' where id = %L', v_vehicle))
     or not pg_temp.refused(format('update public.vehicles set capacity_kg = 9000 where id = %L', v_vehicle)) then
    raise exception 'CHECK 2: the details of an approved vehicle are locked';
  end if;
  if pg_temp.refused(format('update public.vehicles set make_id = %L where id = %L', current_setting('t.make'), v_vehicle))
     or pg_temp.refused(format('update public.vehicles set photo_urls = ''{a.jpg}'' where id = %L', v_vehicle)) then
    raise exception 'CHECK 2: a blank make can be filled in, and photos added';
  end if;
  if not pg_temp.refused(format('update public.vehicles set make_id = null where id = %L', v_vehicle)) then
    raise exception 'CHECK 2: a make, once given, is locked';
  end if;
end $$;

-- 3. Driver approved: locked, but documents can be replaced.
reset role;
select null from set_config('request.jwt.claims', '', true);
update public.drivers set verification_status = 'verified' where id = current_setting('t.driver')::uuid;
set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.driver'), 'role', 'authenticated')::text, true);
do $$
declare
  v_driver uuid := current_setting('t.driver')::uuid;
  v_vehicle uuid := current_setting('t.vehicle')::uuid;
  v_doc record;
  v_new uuid;
  v_failed boolean;
begin
  if not pg_temp.refused(format('update public.drivers set licence_number = ''LIC-3'' where id = %L', v_driver))
     or not pg_temp.refused(format('update public.driver_documents set document_number = ''Z'' where driver_id = %L', v_driver))
     or not pg_temp.refused(format('update public.vehicle_documents set document_number = ''Z'' where vehicle_id = %L', v_vehicle)) then
    raise exception 'CHECK 3: an approved driver''s details are locked';
  end if;
  if pg_temp.refused(format('update public.drivers set is_available = false where id = %L', v_driver)) then
    raise exception 'CHECK 3: an approved driver can still go online and offline';
  end if;
  if (select count(*) from public.driver_my_documents()) <> 3 then
    raise exception 'CHECK 3: the driver sees their own and their vehicle''s documents';
  end if;

  for v_doc in select * from public.driver_my_documents() loop
    v_failed := false;
    begin
      perform public.driver_replace_document(v_doc.document_id, 'elsewhere/new.jpg', 'image/jpeg', 1, 'NEW', current_date + 400);
    exception when invalid_parameter_value then v_failed := true; end;
    if not v_failed then raise exception 'CHECK 3: a file outside the folder is refused'; end if;
    if v_doc.expiry_required then
      v_failed := false;
      begin
        perform public.driver_replace_document(v_doc.document_id, v_doc.subject_id || '/new.jpg', 'image/jpeg', 1, 'NEW');
      exception when invalid_parameter_value then v_failed := true; end;
      if not v_failed then raise exception 'CHECK 3: % needs an expiry date', v_doc.code; end if;
    end if;
    v_new := public.driver_replace_document(v_doc.document_id, v_doc.subject_id || '/new.jpg', 'image/jpeg', 1, 'NEW',
      case when v_doc.expiry_required then current_date + 400 end);
    if not exists (select 1 from public.driver_my_documents() m
                    where m.document_id = v_new and m.document_number = 'NEW' and m.status = 'pending') then
      raise exception 'CHECK 3: the new % is the current one', v_doc.code;
    end if;
  end loop;
  if (select count(*) from public.driver_my_documents()) <> 3 then
    raise exception 'CHECK 3: replacing keeps one current document per type';
  end if;
end $$;

reset role;
do $$
begin
  if (select count(*) from public.driver_documents
       where driver_id = current_setting('t.driver')::uuid and not is_current and superseded_by is not null) <> 2 then
    raise exception 'CHECK 3: the old documents are kept as history';
  end if;
  if (select (licence_number, licence_expiry) from public.drivers where id = current_setting('t.driver')::uuid)
     is distinct from row('NEW'::text, current_date + 400) then
    raise exception 'CHECK 3: the licence on the driver follows the document';
  end if;
  if (select count(*) from public.verification_requests
       where request_type = 'document_renewal' and status = 'pending'
         and (driver_id = current_setting('t.driver')::uuid or vehicle_id = current_setting('t.vehicle')::uuid)) <> 2 then
    raise exception 'CHECK 3: staff get one request for the driver and one for the vehicle';
  end if;
end $$;

-- 4. Somebody else cannot replace them, and a fleet can replace its own.
set local role authenticated;
select null from set_config('t.doc',
  (select document_id::text from public.driver_my_documents() where code = 'driving_licence'), true);
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.owner'), 'role', 'authenticated', 'aal', 'aal2')::text, true);
do $$
declare
  v_fleet uuid := current_setting('t.fleet')::uuid;
  v_vehicle uuid;
  v_type uuid;
  v_first uuid;
  v_second uuid;
  v_failed boolean := false;
begin
  begin
    perform public.driver_replace_document(current_setting('t.doc')::uuid,
      current_setting('t.driver') || '/x.jpg', 'image/jpeg', 1, 'X', current_date + 1);
  exception when no_data_found then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 4: a stranger must not replace a document'; end if;

  v_vehicle := public.fleet_add_vehicle(v_fleet, (select id from public.vehicle_types where is_active limit 1), 'T 0214 CCC', 1000,
    p_year => 2015::smallint, p_color => 'White');
  select id into v_type from public.document_types where code = 'insurance_certificate' and country_id is null;
  v_first := public.fleet_add_document(v_fleet, 'vehicle', v_vehicle, v_type, v_vehicle || '/1.pdf', 'application/pdf', 1, 'A', null, current_date + 30);
  v_second := public.fleet_add_document(v_fleet, 'vehicle', v_vehicle, v_type, v_vehicle || '/2.pdf', 'application/pdf', 1, 'B', null, current_date + 60);
  if (select document_id from public.fleet_document_checklist(v_fleet, 'vehicle', v_vehicle) where document_type_id = v_type) is distinct from v_second then
    raise exception 'CHECK 4: a fleet''s new document replaces the old one';
  end if;
end $$;

reset role;
\echo 'CHECKED DETAILS AND RENEWAL: ALL CHECKS PASSED'
rollback;
