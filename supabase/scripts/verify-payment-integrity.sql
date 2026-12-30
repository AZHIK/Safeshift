-- Verifies 0225_payment_integrity.sql and 0228_fleet_and_business_write_access.sql inside a transaction that is always
-- rolled back. Uses the seeded local jobs.
--
--   docker exec -i supabase_db_safeshift psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 < supabase/scripts/verify-payment-integrity.sql

begin;

create function pg_temp.error_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return null;
exception when others then
  return sqlerrm;
end $$;

create function pg_temp.act_as(p_profile text) returns void
language sql as $$
  select set_config('request.jwt.claims', case when p_profile is null then ''
    else json_build_object('sub', p_profile, 'role', 'authenticated')::text end, true);
$$;

do $$
declare
  c_job      constant uuid := '4f000000-0000-4000-8000-000000000001';
  c_customer constant uuid := 'c0000000-0000-4000-8000-000000000001';
  c_driver   constant uuid := 'd0000000-0000-4000-8000-000000000001';
  c_selcom   constant uuid := '5b000000-0000-4000-8000-000000000001';
  c_dup      constant uuid := 'aaaaaaaa-0000-4000-8000-000000000225';
  v_cancel   text := format('select public.job_cancel(%L, %L, %L)', c_job, c_customer, 'changed my mind');
  v_before   numeric;
  v_status   text;
  v_error    text;
begin
  -- 1. Clients cannot declare a payment or refund themselves.
  if has_function_privilege('authenticated', 'public.job_pay(uuid,uuid,uuid,text,text)', 'execute')
     or has_function_privilege('authenticated', 'public.job_refund(uuid,numeric,text,text)', 'execute') then
    raise exception 'CHECK 1 FAIL: a client can call job_pay or job_refund';
  end if;

  -- 2. Refunding a duplicate charge leaves the driver and the job alone.
  insert into public.payments (id, job_id, customer_id, provider_id, amount, currency_code,
    provider_reference, provider_status, payment_type)
  values (c_dup, c_job, c_customer, c_selcom, 29559, 'TZS', 'verify-0225-dup', 'pending', 'charge');
  perform public.job_pay_complete(c_dup, 'verify-0225-dup', 'succeeded');
  select cached_balance into v_before from public.wallets where profile_id = c_driver;
  perform public.payment_refund(c_dup, 29559, 'full', 'charged twice');
  if (select cached_balance from public.wallets where profile_id = c_driver) <> v_before
     or (select payment_status::text from public.jobs where id = c_job) = 'refunded' then
    raise exception 'CHECK 2 FAIL: refunding a duplicate charge touched the driver or the job';
  end if;
  if not exists (select 1 from public.refunds where payment_id = c_dup and status = 'processing') then
    raise exception 'CHECK 3 FAIL: the duplicate charge refund was not recorded';
  end if;

  -- 3. The customer cannot cancel once the goods are with the driver.
  foreach v_status in array array['loading', 'in_transit', 'arrived_destination', 'delivered'] loop
    set local session_replication_role = replica;
    update public.jobs set status = v_status::public.job_status, payment_status = 'pending' where id = c_job;
    set local session_replication_role = origin;
    perform pg_temp.act_as(c_customer::text);
    v_error := pg_temp.error_of(v_cancel);
    perform pg_temp.act_as(null);
    if v_error is null or v_error not like 'the goods are already with the driver%' then
      raise exception 'CHECK 4 FAIL: cancel in % gave: %', v_status, coalesce(v_error, 'success');
    end if;
  end loop;

  -- 4. One prompt at a time, and an expired one does not block cash.
  perform public.job_payment_initiate(c_job, 'selcom', null, 'verify-0225-a');
  v_error := pg_temp.error_of(format(
    'select public.job_payment_initiate(%L, %L, null, %L)', c_job, 'selcom', 'verify-0225-b'));
  if v_error is null or v_error not like '%already waiting for approval%' then
    raise exception 'CHECK 5 FAIL: a second prompt gave: %', coalesce(v_error, 'success');
  end if;
  if pg_temp.error_of(format('select public.job_record_cash_payment(%L)', c_job)) is null then
    raise exception 'CHECK 6 FAIL: cash was recorded while a prompt was open';
  end if;
  set local session_replication_role = replica;
  update public.payments set created_at = now() - interval '11 minutes'
   where job_id = c_job and provider_status = 'pending' and payment_type = 'charge';
  set local session_replication_role = origin;
  v_error := pg_temp.error_of(format('select public.job_record_cash_payment(%L)', c_job));
  if v_error is not null then
    raise exception 'CHECK 7 FAIL: an expired prompt still blocks cash: %', v_error;
  end if;

  -- 5. Nobody sets their own commission or credit limit.
  if has_any_column_privilege('authenticated', 'public.fleets', 'insert, update')
     or has_column_privilege('authenticated', 'public.business_accounts', 'credit_limit', 'insert')
     or has_column_privilege('authenticated', 'public.business_accounts', 'current_balance', 'insert')
     or has_column_privilege('authenticated', 'public.business_accounts', 'verified_at', 'insert') then
    raise exception 'CHECK 8 FAIL: a client can write its own commission or credit terms';
  end if;

  raise notice 'PAYMENT INTEGRITY VERIFICATION: 8 PASS, 0 FAIL';
end $$;

rollback;
