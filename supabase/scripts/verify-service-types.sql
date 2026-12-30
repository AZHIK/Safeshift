-- Verifies 0219_service_types.sql inside a transaction that is always rolled
-- back.
--
--   docker exec -i supabase_db_safeshift psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 < supabase/scripts/verify-service-types.sql
--
-- Needs: an active city, a vehicle type, a pricing plan version and a profile.

begin;

-- A quote shaped like one quote_calculate_and_persist() writes.
create function pg_temp.make_quote(p_scheduled_at timestamptz) returns uuid
language plpgsql as $$
declare
  v_request uuid := gen_random_uuid();
  v_quote   uuid := gen_random_uuid();
  v_city    public.cities;
begin
  select * into v_city from public.cities where is_active limit 1;
  insert into public.quote_requests (
    id, country_id, city_id, customer_id, pickup_location, pickup_address,
    destination_location, destination_address, vehicle_type_id, scheduled_at
  ) values (
    v_request, v_city.country_id, v_city.id, (select id from public.profiles limit 1),
    'SRID=4326;POINT(39.27 -6.81)', 'Kariakoo',
    'SRID=4326;POINT(39.23 -6.75)', 'Mbezi',
    (select id from public.vehicle_types where is_active limit 1), p_scheduled_at
  );
  insert into public.quotes (
    id, quote_request_id, pricing_plan_version_id, currency_code, base_fare,
    distance_charge, time_charge, subtotal, vat, total, pricing_breakdown_snapshot,
    distance_km, estimated_duration_min, expires_at
  ) values (
    v_quote, v_request, (select id from public.pricing_plan_versions limit 1), 'TZS',
    1000, 2000, 500, 3500, 630, 4130, '{}'::jsonb, 8, 20, now() + interval '15 minutes'
  );
  return v_quote;
end $$;

create function pg_temp.rejects(p_sql text) returns boolean
language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return true;
end $$;

do $$
declare
  v_quote uuid;
  v_job   uuid;
  v_fn    oid := 'public.quote_set_service(uuid,public.service_type,jsonb)'::regprocedure;
begin
  -- 1. Catalogue and privileges
  if (select count(*) from public.service_catalog where is_active) <> 3
     or (select count(*) from public.service_catalog) <> 5 then
    raise exception 'CHECK 1 FAIL: expected five services, three of them active (0223)';
  end if;
  if has_function_privilege('authenticated', v_fn, 'EXECUTE')
     or has_function_privilege('anon', v_fn, 'EXECUTE') then
    raise exception 'CHECK 2 FAIL: a client can attach a service directly';
  end if;
  if not has_function_privilege('service_role', v_fn, 'EXECUTE') then
    raise exception 'CHECK 3 FAIL: quote-calculate cannot attach a service';
  end if;

  -- 2. A service and its details reach the job, and stay
  v_quote := pg_temp.make_quote(null);
  perform public.quote_set_service(v_quote, 'delivery',
    '{"recipient_name":"Asha","recipient_phone":"+255700000000"}');
  insert into public.jobs (quote_id) values (v_quote) returning id into v_job;
  if (select service_type from public.jobs where id = v_job) <> 'delivery'
     or (select service_details ->> 'recipient_name' from public.jobs where id = v_job) <> 'Asha' then
    raise exception 'CHECK 4 FAIL: the job did not copy its quote''s service';
  end if;
  if not pg_temp.rejects(format(
       'update public.jobs set service_type = %L where id = %L', 'general', v_job)) then
    raise exception 'CHECK 5 FAIL: a job''s service could be changed';
  end if;
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'general', '{}')) then
    raise exception 'CHECK 6 FAIL: a quote with a job could change service';
  end if;

  -- 3. A plain quote stays general
  v_quote := pg_temp.make_quote(null);
  insert into public.jobs (quote_id) values (v_quote) returning id into v_job;
  if (select service_type from public.jobs where id = v_job) <> 'general' then
    raise exception 'CHECK 7 FAIL: a job without a service is not general';
  end if;

  -- 4. Booking rules from the catalogue
  v_quote := pg_temp.make_quote(null);
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'kuhama',
       '{"move_kind":"house","move_size":"two_bedroom"}')) then
    raise exception 'CHECK 8 FAIL: an unscheduled move was accepted';
  end if;
  v_quote := pg_temp.make_quote(now() + interval '1 hour');
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'kuhama',
       '{"move_kind":"house","move_size":"two_bedroom"}')) then
    raise exception 'CHECK 9 FAIL: a move inside the 2-hour lead time was accepted';
  end if;
  -- Same-day moves a few hours ahead are fine (0221).
  v_quote := pg_temp.make_quote(now() + interval '3 hours');
  perform public.quote_set_service(v_quote, 'kuhama',
    '{"move_kind":"house","move_size":"room"}');
  v_quote := pg_temp.make_quote(now() + interval '2 days');
  perform public.quote_set_service(v_quote, 'kuhama',
    '{"move_kind":"office","move_size":"small_office"}');

  -- 5. Required details
  v_quote := pg_temp.make_quote(null);
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'tuma_mkoani',
       '{"bus_operator":"Example Coach"}')) then
    raise exception 'CHECK 10 FAIL: Tuma mkoani without a receiver was accepted';
  end if;
  -- Tuma and Pokea mkoani are switched off until the bus systems phase
  -- (0223), even with complete details.
  v_quote := pg_temp.make_quote(null);
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'tuma_mkoani',
       '{"bus_operator":"Example Coach","destination_town":"Mbeya","receiving_station":"Mbeya bus stand","receiver_phone":"+255700000000"}')) then
    raise exception 'CHECK 10 FAIL: Tuma mkoani can still be booked';
  end if;
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'pokea_mkoani',
       '{"bus_operator":"Example Coach","waybill_number":"A123"}')) then
    raise exception 'CHECK 10 FAIL: Pokea mkoani can still be booked';
  end if;
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'delivery',
       '{"recipient_name":"A","recipient_phone":"0700","cod_amount_tzs":-5}')) then
    raise exception 'CHECK 11 FAIL: a negative COD amount was accepted';
  end if;

  -- 6. A switched-off service cannot be booked
  update public.service_catalog set is_active = false where service_type = 'after_shopping';
  if not pg_temp.rejects(format(
       'select public.quote_set_service(%L, %L, %L)', v_quote, 'after_shopping', '{}')) then
    raise exception 'CHECK 12 FAIL: an inactive service was accepted';
  end if;

  -- 7. Drivers see personal details only once assigned
  v_quote := pg_temp.make_quote(null);
  perform public.quote_set_service(v_quote, 'delivery',
    '{"recipient_name":"Asha","recipient_phone":"0700000000","cod_amount_tzs":5000}');
  insert into public.jobs (quote_id) values (v_quote) returning id into v_job;
  perform set_config('t.job', v_job::text, true);

end $$;

-- A driver with a live offer, then the same driver once assigned.
do $$
declare
  v_driver uuid := gen_random_uuid();
  v_job uuid := current_setting('t.job')::uuid;
  v_details jsonb;
begin
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at, confirmation_token,
    recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change,
    phone_change_token, reauthentication_token)
  values ('00000000-0000-0000-0000-000000000000', v_driver, 'authenticated', 'authenticated',
    'verify-0219-' || substr(v_driver::text, 1, 8) || '@example.com', now(), now(), '', '', '', '', '', '', '', '');
  insert into public.drivers (id, country_id)
    values (v_driver, (select country_id from public.cities where is_active limit 1));
  perform set_config('t.driver', v_driver::text, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_driver, 'role', 'authenticated')::text, true);

  if exists (select 1 from public.driver_job_service(v_job)) then
    raise exception 'CHECK 13 FAIL: a driver without an offer can read the service';
  end if;

  insert into public.job_offers (job_id, driver_id, expires_at)
    values (v_job, v_driver, now() + interval '2 minutes');
  select service_details into v_details from public.driver_job_service(v_job);
  if v_details is null or v_details ? 'recipient_phone' or v_details ? 'cod_amount_tzs' then
    raise exception 'CHECK 14 FAIL: an offered driver sees personal details: %', v_details;
  end if;

  alter table public.jobs disable trigger user;
  update public.jobs set driver_id = v_driver where id = v_job;
  alter table public.jobs enable trigger user;
  select service_details into v_details from public.driver_job_service(v_job);
  if v_details ->> 'recipient_phone' is distinct from '0700000000' then
    raise exception 'CHECK 15 FAIL: the assigned driver cannot see the recipient';
  end if;

  raise notice 'SERVICE TYPES VERIFICATION: 15 PASS, 0 FAIL';
end $$;

rollback;
