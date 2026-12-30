-- Verifies 0189_fleet_owner_operations.sql against real data, acting as a
-- fleet owner, inside a transaction that is always rolled back.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/scripts/verify-fleet-owner-operations.sql
--
-- Needs: an active city, an active vehicle type, a driver document type and
-- a vehicle document type, and one completed or active job without commission.

begin;

-- ---------------------------------------------------------------------------
-- Fixture (as the database owner): two fleet owners, a fleet each, a driver.
-- ---------------------------------------------------------------------------
do $$
declare
  v_owner uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_job public.jobs;
  v_city public.cities;
  v_fleet uuid := gen_random_uuid();
  v_other_fleet uuid := gen_random_uuid();
begin
  select j.* into v_job from public.jobs j
   where j.status = 'completed' and j.driver_id is not null and j.completed_at is not null
     and not exists (select 1 from public.commission_ledger cl where cl.job_id = j.id)
   order by j.completed_at desc limit 1;
  -- A freshly seeded database has none, so finish the job that is under way.
  if v_job.id is null then
    update public.jobs j
       set status = 'completed', completed_at = now(), payment_method = 'mpesa'
     where j.id = (select c.id from public.jobs c
                    where c.driver_id is not null and c.status between 'accepted' and 'delivered'
                      and not exists (select 1 from public.commission_ledger cl where cl.job_id = c.id)
                    limit 1)
    returning j.* into v_job;
  end if;
  if v_job.id is null then
    raise exception 'FIXTURE: need a completed or active job without commission';
  end if;
  select c.* into v_city from public.cities c where c.id = v_job.city_id;

  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at, confirmation_token,
    recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change,
    phone_change_token, reauthentication_token)
  select '00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated',
         'claude-e2e-fleet-' || substr(u::text, 1, 8) || '@example.com', now(), now(), '', '', '', '', '', '', '', ''
    from unnest(array[v_owner, v_other]) u;
  update public.profiles set primary_role = 'fleet_owner', default_country_id = v_city.country_id, is_active = true
   where id in (v_owner, v_other);
  insert into public.admin_roles (profile_id, role_name, country_id, is_active)
  values (v_owner, 'fleet_owner', v_city.country_id, true), (v_other, 'fleet_owner', v_city.country_id, true);

  insert into public.fleets (id, country_id, primary_city_id, name, owner_profile_id)
  values (v_fleet, v_city.country_id, v_city.id, 'Verify Fleet Owner Ops', v_owner),
         (v_other_fleet, v_city.country_id, v_city.id, 'Someone Else''s Fleet', v_other);

  -- The job's driver works for the fleet (joined before the job).
  update public.fleet_members set is_active = false, left_at = now() where driver_id = v_job.driver_id and is_active;
  insert into public.fleet_members (fleet_id, driver_id, role, joined_at)
  values (v_fleet, v_job.driver_id, 'driver', v_job.created_at - interval '1 day');
  update public.drivers set current_fleet_id = v_fleet, current_vehicle_id = null where id = v_job.driver_id;
  update public.vehicle_assignments set is_active = false, unassigned_at = now() where driver_id = v_job.driver_id and is_active;

  perform set_config('t.owner', v_owner::text, true);
  perform set_config('t.other', v_other::text, true);
  perform set_config('t.fleet', v_fleet::text, true);
  perform set_config('t.other_fleet', v_other_fleet::text, true);
  perform set_config('t.job', v_job.id::text, true);
  perform set_config('t.driver', v_job.driver_id::text, true);
  perform set_config('t.country', v_city.country_id::text, true);
  perform set_config('t.vtype', (select id::text from public.vehicle_types where is_active limit 1), true);
  perform set_config('t.vdoc', (select id::text from public.document_types where is_active and applies_to in ('vehicle', 'both') limit 1), true);
end $$;

-- ---------------------------------------------------------------------------
-- 1. Commission on a fleet driver's job is recorded for the fleet, and the
--    payout batch pays it to the fleet (as the service context).
-- ---------------------------------------------------------------------------
do $$
declare
  v_ledger uuid;
  v_job public.jobs;
  v_batch uuid;
  v_payout public.payouts;
begin
  select * into v_job from public.jobs where id = current_setting('t.job')::uuid;
  -- A rule for the job's country makes sure commission can be calculated.
  update public.fleets set commission_rate_override = 12.5 where id = current_setting('t.fleet')::uuid;
  v_ledger := public.calculate_and_record_commission(v_job.id);
  if not exists (select 1 from public.fleet_billing_events
                  where commission_ledger_id = v_ledger and fleet_id = current_setting('t.fleet')::uuid
                    and fleet_commission_rate = 12.5) then
    raise exception 'CHECK 1: the fleet job was not recorded for the fleet at its 12.5%% rate';
  end if;

  -- A batch pays at most what the driver's wallet holds.
  perform public.wallet_credit(v_job.driver_id, 1000000, 'TZS', 'adjustment');

  v_batch := public.create_payout_batch(
    current_setting('t.country')::uuid,
    date_trunc('day', v_job.completed_at) - interval '1 day',
    date_trunc('day', v_job.completed_at) + interval '2 day');
  select * into v_payout from public.payouts
   where batch_id = v_batch and driver_id = v_job.driver_id and fleet_id = current_setting('t.fleet')::uuid;
  if v_payout.id is null then
    raise exception 'CHECK 1: the batch has no payout to the fleet for the fleet driver''s job';
  end if;
  if not exists (select 1 from public.payout_items where payout_id = v_payout.id and job_id = v_job.id) then
    raise exception 'CHECK 1: the fleet payout does not include the job';
  end if;
  if public.payout_destination_phone(v_payout.id) is distinct from
     (select phone from public.profiles where id = current_setting('t.owner')::uuid) then
    raise exception 'CHECK 1: without a payout phone, a fleet payout goes to the owner''s phone';
  end if;
  update public.fleets set payout_phone = '+255700000001' where id = current_setting('t.fleet')::uuid;
  if public.payout_destination_phone(v_payout.id) <> '+255700000001' then
    raise exception 'CHECK 1: a fleet payout must go to the fleet''s payout phone';
  end if;
  perform set_config('t.vehicle_reg', 'T ' || (100 + floor(random() * 800))::int || ' VFO', true);
end $$;

-- ---------------------------------------------------------------------------
-- 2. The owner runs the fleet.
-- ---------------------------------------------------------------------------
set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.owner'), 'role', 'authenticated', 'aal', 'aal2')::text, true);

do $$
declare
  v_fleet uuid := current_setting('t.fleet')::uuid;
  v_driver uuid := current_setting('t.driver')::uuid;
  v_vehicle uuid;
  v_doc uuid;
  v_failed boolean;
  v_overview jsonb;
  v_earnings jsonb;
begin
  if (select count(*) from public.fleet_my_fleets()) <> 1 then
    raise exception 'CHECK 2: an owner sees exactly their own fleet';
  end if;
  if (select count(*) from public.fleet_driver_list(v_fleet) where driver_id = v_driver) <> 1 then
    raise exception 'CHECK 2: the fleet''s driver is listed';
  end if;

  v_vehicle := public.fleet_add_vehicle(v_fleet, current_setting('t.vtype')::uuid, current_setting('t.vehicle_reg'), 3000, null, null, 2020::smallint, 'White');
  -- Checked through the owner's own functions: an owner cannot read the
  -- tables directly (row-level security), which is the point.
  if not exists (select 1 from public.fleet_vehicle_list(v_fleet) where vehicle_id = v_vehicle
                  and verification_status = 'pending') then
    raise exception 'CHECK 2: an added vehicle is owned by the fleet and awaits verification';
  end if;

  v_failed := false;
  begin perform public.fleet_add_vehicle(v_fleet, current_setting('t.vtype')::uuid, lower(current_setting('t.vehicle_reg')), 3000, null, null, 2020::smallint, 'White');
  exception when unique_violation then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 2: a registration number already on SafeShift is refused'; end if;

  -- Storage: the owner may upload into their driver's and vehicle's folders only.
  insert into storage.objects (bucket_id, name) values ('driver-documents', v_driver::text || '/verify-licence.pdf');
  insert into storage.objects (bucket_id, name) values ('vehicle-documents', v_vehicle::text || '/verify-registration.pdf');
  v_failed := false;
  begin
    insert into storage.objects (bucket_id, name) values ('driver-documents', gen_random_uuid()::text || '/stranger.pdf');
  exception when insufficient_privilege then v_failed := true;
  end;
  if not v_failed then raise exception 'CHECK 2: an owner must not upload into a stranger''s document folder'; end if;

  perform public.fleet_assign_vehicle(v_fleet, v_vehicle, v_driver);
  if (select vehicle_id from public.fleet_driver_list(v_fleet) where driver_id = v_driver) is distinct from v_vehicle then
    raise exception 'CHECK 2: assigning gives the driver the vehicle';
  end if;

  v_doc := public.fleet_add_document(v_fleet, 'vehicle', v_vehicle, current_setting('t.vdoc')::uuid,
    v_vehicle::text || '/registration.pdf', 'application/pdf', 1234, 'REG-1', null, current_date + 365);
  if (public.fleet_overview(v_fleet) ->> 'documents_pending')::int < 1 then
    raise exception 'CHECK 2: a document opens a verification request';
  end if;
  v_failed := false;
  begin perform public.fleet_add_document(v_fleet, 'vehicle', v_vehicle, current_setting('t.vdoc')::uuid,
    v_driver::text || '/elsewhere.pdf', 'application/pdf', 1, null, null, null);
  exception when invalid_parameter_value then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 2: a file outside the vehicle''s folder is refused'; end if;

  -- The same standard as the driver app (migration 0192): a number is required.
  v_failed := false;
  begin perform public.fleet_add_document(v_fleet, 'vehicle', v_vehicle, current_setting('t.vdoc')::uuid,
    v_vehicle::text || '/no-number.pdf', 'application/pdf', 1, ' ', null, current_date + 30);
  exception when invalid_parameter_value then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 2: a document without its number is refused'; end if;
  if not exists (select 1 from public.fleet_document_checklist(v_fleet, 'vehicle', v_vehicle) where is_required and is_missing) then
    raise exception 'CHECK 2: the checklist shows the vehicle''s missing required documents';
  end if;
  if exists (select 1 from public.fleet_document_checklist(v_fleet, 'vehicle', v_vehicle)
              where document_type_id = current_setting('t.vdoc')::uuid and is_missing) then
    raise exception 'CHECK 2: the uploaded document counts as on file';
  end if;

  if (select count(*) from public.fleet_documents(v_fleet, 'vehicle', v_vehicle)) <> 1 then
    raise exception 'CHECK 2: the vehicle''s document is listed';
  end if;

  v_overview := public.fleet_overview(v_fleet);
  if (v_overview -> 'vehicles' ->> 'total')::int <> 1 or (v_overview -> 'drivers' ->> 'total')::int <> 1 then
    raise exception 'CHECK 2: overview counts (%)', v_overview;
  end if;

  if (select count(*) from public.fleet_jobs(v_fleet, 'completed')) < 1 then
    raise exception 'CHECK 2: the fleet driver''s completed job is listed';
  end if;

  v_earnings := public.fleet_earnings(v_fleet, now() - interval '400 days', now() + interval '1 day');
  if (v_earnings -> 'totals' ->> 'jobs')::int < 1 or jsonb_array_length(v_earnings -> 'payouts') < 1 then
    raise exception 'CHECK 2: earnings show the job and the payout (%)', v_earnings;
  end if;
  if (select count(*) from public.fleet_statement(v_fleet, now() - interval '400 days', now() + interval '1 day')) < 1 then
    raise exception 'CHECK 2: the statement lists the job';
  end if;

  perform public.fleet_update_profile(v_fleet, 'Verify Trading', 'TIN-1', 'ops@fleet.example', '+255 700 000 002',
    '+255700000003', null, null);
  if (public.fleet_profile(v_fleet) ->> 'payout_phone') <> '+255700000003' then
    raise exception 'CHECK 2: the payout phone is saved';
  end if;
  v_failed := false;
  begin perform public.fleet_update_profile(v_fleet, null, null, null, null, '0712', null, null);
  exception when invalid_parameter_value then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 2: a payout phone without a country code is refused'; end if;

  perform public.fleet_unassign_vehicle(v_fleet, v_vehicle);
  perform public.fleet_set_vehicle_active(v_fleet, v_vehicle, false, 'Sold the truck');
  if (select is_active from public.fleet_vehicle_list(v_fleet) where vehicle_id = v_vehicle) then
    raise exception 'CHECK 2: a retired vehicle is inactive';
  end if;

  perform public.fleet_remove_driver(v_fleet, v_driver, 'Left the company');
  if exists (select 1 from public.fleet_driver_list(v_fleet) where driver_id = v_driver) then
    raise exception 'CHECK 2: a removed driver is out of the fleet';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Another owner cannot touch this fleet.
-- ---------------------------------------------------------------------------
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.other'), 'role', 'authenticated', 'aal', 'aal2')::text, true);

do $$
declare
  v_fleet uuid := current_setting('t.fleet')::uuid;
  v_failed boolean;
begin
  v_failed := false;
  begin perform public.fleet_overview(v_fleet);
  exception when insufficient_privilege then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 3: another owner must not see this fleet'; end if;

  v_failed := false;
  begin perform public.fleet_add_vehicle(v_fleet, current_setting('t.vtype')::uuid, 'T 999 XXX', 1000, null, null, 2020::smallint, 'White');
  exception when insufficient_privilege then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 3: another owner must not add vehicles to this fleet'; end if;

  if (select count(*) from public.fleet_vehicle_list(v_fleet)) <> 0 then
    raise exception 'CHECK 3: another owner must not list this fleet''s vehicles';
  end if;
end $$;

-- 4. Without the second sign-in step an owner has no access.
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.owner'), 'role', 'authenticated', 'aal', 'aal1')::text, true);

do $$
declare
  v_failed boolean := false;
begin
  begin perform public.fleet_overview(current_setting('t.fleet')::uuid);
  exception when insufficient_privilege then v_failed := true; end;
  if not v_failed then raise exception 'CHECK 4: an owner without the second sign-in step must be refused'; end if;
end $$;

reset role;

-- 5. What the owner did, as stored (read as the database owner).
do $$
begin
  if exists (select 1 from public.fleet_members where fleet_id = current_setting('t.fleet')::uuid
              and driver_id = current_setting('t.driver')::uuid and is_active)
     or (select current_fleet_id from public.drivers where id = current_setting('t.driver')::uuid) is not null then
    raise exception 'CHECK 5: the removed driver is still in the fleet';
  end if;
  if not exists (select 1 from public.verification_requests vr join public.vehicles v on v.id = vr.vehicle_id
                  where v.owner_fleet_id = current_setting('t.fleet')::uuid and vr.status = 'pending') then
    raise exception 'CHECK 5: the vehicle''s verification request was not opened';
  end if;
end $$;

-- 6. SafeShift cannot approve a vehicle that lacks a required document.
do $$
declare
  v_admin uuid;
  v_request uuid;
begin
  select profile_id into v_admin from public.admin_roles
   where role_name = 'super_admin' and is_active and revoked_at is null and country_id is null limit 1;
  select vr.id into v_request from public.verification_requests vr join public.vehicles v on v.id = vr.vehicle_id
   where v.owner_fleet_id = current_setting('t.fleet')::uuid and vr.status = 'pending' limit 1;
  if v_admin is null or v_request is null then
    raise exception 'FIXTURE: need a super admin and the vehicle''s request';
  end if;
  if (select count(*) from (select 1 from public.document_requirements('vehicle', current_setting('t.country')::uuid)
                             where is_required) x) < 2 then
    raise notice 'CHECK 6 skipped: the catalogue requires fewer than two vehicle documents';
    return;
  end if;
  perform set_config('t.admin', v_admin::text, true);
  perform set_config('t.request', v_request::text, true);
end $$;

set local role authenticated;
select null from set_config('request.jwt.claims',
  json_build_object('sub', current_setting('t.admin'), 'role', 'authenticated', 'aal', 'aal2')::text, true);

do $$
declare
  v_failed boolean := false;
begin
  if coalesce(current_setting('t.request', true), '') = '' then return; end if;
  if cardinality(public.verification_missing_documents(current_setting('t.request')::uuid)) = 0 then
    raise exception 'CHECK 6: the checks team sees what is missing';
  end if;
  begin
    perform public.admin_approve_verification(current_setting('t.request')::uuid, 'verify script');
  exception when check_violation then v_failed := sqlerrm like 'Cannot approve yet%';
  end;
  if not v_failed then raise exception 'CHECK 6: a vehicle missing required documents must not be approved'; end if;
end $$;

reset role;

select 'verify-fleet-owner-operations: all checks passed' as result;

rollback;
