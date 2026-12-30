-- Verifies 0225, 0228, 0229 and 0231 (payment integrity, write access, payouts, wallets) inside a transaction that is always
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
  c_snippe   constant uuid := '5b000000-0000-4000-8000-000000000003';
  c_payout   constant uuid := 'aaaaaaaa-0000-4000-8000-000000000229';
  c_dup      constant uuid := 'aaaaaaaa-0000-4000-8000-000000000225';
  v_cancel   text := format('select public.job_cancel(%L, %L, %L)', c_job, c_customer, 'changed my mind');
  v_before   numeric;
  v_status   text;
  v_net      numeric;
  v_payment  uuid;
  v_payer    uuid;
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
  values (c_dup, c_job, c_customer, c_snippe, 29559, 'TZS', 'verify-0225-dup', 'pending', 'charge');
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

  -- 3. The customer can cancel until the driver sets off for the destination.
  foreach v_status in array array['accepted', 'heading_to_pickup', 'arrived', 'cargo_verified', 'loading'] loop
    set local session_replication_role = replica;
    update public.jobs set status = v_status::public.job_status, payment_status = 'pending' where id = c_job;
    set local session_replication_role = origin;
    perform pg_temp.act_as(c_customer::text);
    begin
      execute v_cancel;
      raise exception 'cancelled';  -- undoes it, for the next round
    exception when others then
      v_error := sqlerrm;
    end;
    perform pg_temp.act_as(null);
    if v_error <> 'cancelled' then
      raise exception 'CHECK 4 FAIL: the customer could not cancel in %: %', v_status, v_error;
    end if;
  end loop;
  foreach v_status in array array['in_transit', 'arrived_destination', 'delivered'] loop
    set local session_replication_role = replica;
    update public.jobs set status = v_status::public.job_status, payment_status = 'pending' where id = c_job;
    set local session_replication_role = origin;
    perform pg_temp.act_as(c_customer::text);
    v_error := pg_temp.error_of(v_cancel);
    perform pg_temp.act_as(null);
    if v_error is null or v_error not like 'the driver is already heading to the destination%' then
      raise exception 'CHECK 4 FAIL: cancel in % gave: %', v_status, coalesce(v_error, 'success');
    end if;
  end loop;

  -- 4. One prompt at a time, and an expired one does not block cash.
  perform public.job_payment_initiate(c_job, 'snippe', null, 'verify-0225-a');
  v_error := pg_temp.error_of(format(
    'select public.job_payment_initiate(%L, %L, null, %L)', c_job, 'snippe', 'verify-0225-b'));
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

  -- 6. A payout is sent once, and the wallet is debited only on confirmation.
  insert into public.payouts (id, driver_id, period_start, period_end, amount, currency_code,
    gross_earnings, net_amount, payment_provider_id)
  values (c_payout, c_driver, now() - interval '400 days', now() - interval '399 days', 5000, 'TZS', 5000, 5000, c_snippe);
  select cached_balance into v_before from public.wallets where profile_id = c_driver and currency_code = 'TZS';
  if public.payout_claim(c_payout, 'snippe') is null or public.payout_claim(c_payout, 'snippe') is not null then
    raise exception 'CHECK 9 FAIL: a payout must be claimed exactly once';
  end if;
  if public.payout_finish(c_payout, 'failed', null, 'no') <> 'failed'
     or (select cached_balance from public.wallets where profile_id = c_driver and currency_code = 'TZS') <> v_before then
    raise exception 'CHECK 10 FAIL: a failed payout must leave the wallet alone';
  end if;
  select order_reference into v_error from public.payouts where id = c_payout;
  update public.payouts set status = 'pending', attempt = 1 where id = c_payout;
  if public.payout_claim(c_payout, 'snippe') = v_error then
    raise exception 'CHECK 11 FAIL: a retry must use a new reference';
  end if;
  if public.payout_finish(c_payout, 'succeeded') <> 'completed'
     or public.payout_finish(c_payout, 'failed') <> 'completed' then
    raise exception 'CHECK 12 FAIL: a confirmed payout must stay completed';
  end if;
  if (select cached_balance from public.wallets where profile_id = c_driver and currency_code = 'TZS') <> v_before - 5000 then
    raise exception 'CHECK 13 FAIL: a confirmed payout must debit the wallet once';
  end if;

  -- 7. A mobile-money fare never touches the payer's wallet: not a frozen one,
  --    and not that of a driver who booked on their own account.
  select driver_net_earning into v_net from public.commission_ledger where job_id = c_job
   order by calculated_at desc limit 1;
  update public.wallets set is_frozen = true, frozen_reason = 'verify' where profile_id = c_customer;
  foreach v_payer in array array[c_customer, c_driver] loop
    set local session_replication_role = replica;
    update public.jobs set status = 'completed', payment_status = 'pending', customer_id = v_payer where id = c_job;
    set local session_replication_role = origin;
    v_payment := gen_random_uuid();
    insert into public.payments (id, job_id, customer_id, provider_id, amount, currency_code,
      provider_reference, provider_status, payment_type)
    values (v_payment, c_job, v_payer, c_snippe, 29559, 'TZS', v_payment::text, 'pending', 'charge');
    select sum(cached_balance) into v_before from public.wallets where profile_id = v_payer;
    v_error := pg_temp.error_of(format('select public.job_pay_complete(%L, %L, %L)', v_payment, v_payment, 'succeeded'));
    if v_error is not null or (select payment_status::text from public.jobs where id = c_job) <> 'paid' then
      raise exception 'CHECK 14 FAIL: a confirmed payment was not recorded: %', coalesce(v_error, 'job not paid');
    end if;
    if (select sum(cached_balance) from public.wallets where profile_id = v_payer)
       <> v_before + (case when v_payer = c_driver then v_net else 0 end) then
      raise exception 'CHECK 15 FAIL: a mobile-money fare changed the wallet of its payer';
    end if;
  end loop;

  raise notice 'PAYMENT INTEGRITY VERIFICATION: 15 PASS, 0 FAIL';
end $$;

rollback;
