-- ============================================================================
-- 0205 — Redeem promos atomically when a quote becomes a job.
--
-- A quote is a price offer, not a reservation. A promotion must still be
-- live and eligible when that offer is accepted. Locking the promo row makes
-- the count-and-insert operation serial: no concurrent jobs can exceed either
-- the global or per-customer redemption limit.
-- ============================================================================

create or replace function private.redeem_quote_promo(
  p_quote_id uuid,
  p_customer_id uuid,
  p_job_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quote   public.quotes%rowtype;
  v_request public.quote_requests%rowtype;
  v_promo   public.promo_codes%rowtype;
  v_rule    public.promo_code_eligibility_rules%rowtype;
  v_zone_id uuid;
  v_count   integer;
  v_now     timestamptz := now();
begin
  select * into v_quote from public.quotes where id = p_quote_id;
  if not found then
    raise exception 'quote % not found', p_quote_id using errcode = 'P0002';
  end if;
  if v_quote.promo_code_id is null then
    return;
  end if;

  -- A retry for the same job is harmless. The partial unique index below is
  -- the durable backstop for this check.
  if exists (select 1 from public.promo_redemptions where job_id = p_job_id) then
    return;
  end if;

  select * into v_request from public.quote_requests where id = v_quote.quote_request_id;
  if not found then
    raise exception 'quote request for quote % not found', p_quote_id using errcode = 'P0002';
  end if;
  if v_request.customer_id <> p_customer_id then
    raise exception 'quote customer does not match the job customer' using errcode = '23514';
  end if;

  -- Every redemption of a code queues behind this lock. promo_code_valid()
  -- then observes the latest committed redemption count before this insert.
  select * into v_promo from public.promo_codes where id = v_quote.promo_code_id for update;
  if not found then
    raise exception 'promo code for quote % no longer exists', p_quote_id using errcode = 'P0002';
  end if;

  if not public.promo_code_valid(v_promo.id, p_customer_id, v_now) then
    raise exception 'promo code % is no longer valid or has reached its redemption limit', v_promo.code
      using errcode = '22023';
  end if;

  -- Re-check every quote-dependent condition using the saved quote request,
  -- not client input. A promo edited after quote creation cannot be redeemed
  -- against conditions it would no longer pass.
  if v_promo.currency_code is not null and v_promo.currency_code <> v_quote.currency_code then
    raise exception 'promo code % no longer matches this quote currency', v_promo.code
      using errcode = '22023';
  end if;
  if cardinality(v_promo.applicable_vehicle_type_ids) > 0
     and not (v_request.vehicle_type_id = any(v_promo.applicable_vehicle_type_ids)) then
    raise exception 'promo code % no longer applies to this vehicle type', v_promo.code
      using errcode = '22023';
  end if;
  if cardinality(v_promo.applicable_city_ids) > 0
     and not (v_request.city_id = any(v_promo.applicable_city_ids)) then
    raise exception 'promo code % no longer applies to this city', v_promo.code
      using errcode = '22023';
  end if;
  if cardinality(v_promo.applicable_cargo_type_ids) > 0
     and (v_request.cargo_type_id is null or not (v_request.cargo_type_id = any(v_promo.applicable_cargo_type_ids))) then
    raise exception 'promo code % no longer applies to this cargo type', v_promo.code
      using errcode = '22023';
  end if;
  if v_quote.subtotal < v_promo.min_purchase_amount then
    raise exception 'promo code % no longer meets the minimum purchase amount', v_promo.code
      using errcode = '22023';
  end if;

  v_zone_id := nullif(v_quote.pricing_breakdown_snapshot #>> '{service,service_zone_id}', '')::uuid;
  for v_rule in
    select * from public.promo_code_eligibility_rules
     where promo_code_id = v_promo.id
     order by rule_type, id
  loop
    if v_rule.rule_type = 'first_job' then
      if exists (select 1 from public.jobs where customer_id = p_customer_id) then
        raise exception 'promo code % is limited to a customer''s first job', v_promo.code
          using errcode = '22023';
      end if;
    elsif v_rule.rule_type = 'min_jobs_completed' then
      v_count := coalesce((v_rule.rule_value ->> 'min_jobs')::integer, 0);
      if (select count(*) from public.jobs where customer_id = p_customer_id and status = 'completed') < v_count then
        raise exception 'promo code % requires at least % completed jobs', v_promo.code, v_count
          using errcode = '22023';
      end if;
    elsif v_rule.rule_type = 'min_account_age_days' then
      v_count := coalesce((v_rule.rule_value ->> 'min_days')::integer, 0);
      if not exists (
        select 1 from public.profiles
         where id = p_customer_id and created_at <= v_now - make_interval(days => v_count)
      ) then
        raise exception 'promo code % requires an older customer account', v_promo.code
          using errcode = '22023';
      end if;
    elsif v_rule.rule_type = 'specific_zone' then
      if v_zone_id is null or coalesce(
        (v_rule.rule_value ->> 'zone_id')::uuid,
        (v_rule.rule_value ->> 'service_zone_id')::uuid
      ) is distinct from v_zone_id then
        raise exception 'promo code % no longer applies to this service zone', v_promo.code
          using errcode = '22023';
      end if;
    elsif v_rule.rule_type = 'specific_day_of_week' then
      if extract(dow from (v_now at time zone (select timezone from public.cities where id = v_request.city_id)))::integer
         <> coalesce((v_rule.rule_value ->> 'day_of_week')::integer, -1) then
        raise exception 'promo code % is not valid on this day', v_promo.code
          using errcode = '22023';
      end if;
    else
      raise exception 'promo code % has an unsupported eligibility rule', v_promo.code
        using errcode = '22023';
    end if;
  end loop;

  insert into public.promo_redemptions (
    promo_code_id, profile_id, job_id, discount_amount, currency_code, redeemed_at, created_at
  ) values (
    v_promo.id, p_customer_id, p_job_id, v_quote.promo_discount, v_quote.currency_code, v_now, v_now
  );
end;
$$;

comment on function private.redeem_quote_promo(uuid, uuid, uuid) is
  'Locks, revalidates and records a promo redemption when a quote becomes a job.';

revoke all on function private.redeem_quote_promo(uuid, uuid, uuid) from public, anon, authenticated;

-- Every job may have at most one promo redemption, including service retries.
create unique index if not exists promo_redemptions_one_per_job
  on public.promo_redemptions (job_id)
  where job_id is not null;

create or replace function private.prepare_job_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quote   public.quotes%rowtype;
  v_request public.quote_requests%rowtype;
  v_service boolean := private.is_service_context();
begin
  if new.quote_id is null then
    raise exception 'jobs.quote_id is required' using errcode = '23502';
  end if;

  select * into v_quote from public.quotes where id = new.quote_id;
  if not found then
    raise exception 'quote % not found', new.quote_id using errcode = 'P0002';
  end if;
  select * into v_request from public.quote_requests where id = v_quote.quote_request_id;
  if not found then
    raise exception 'quote request for quote % not found', new.quote_id using errcode = 'P0002';
  end if;

  if new.customer_id is null then new.customer_id := v_request.customer_id; end if;
  if new.customer_id <> v_request.customer_id then
    raise exception 'job customer does not match the quote customer' using errcode = '23514';
  end if;
  if new.city_id is null then new.city_id := v_request.city_id; end if;
  if new.city_id <> v_request.city_id then
    raise exception 'job city does not match the quote city' using errcode = '23514';
  end if;

  new.distance_km := v_quote.distance_km;
  new.final_amount := v_quote.total;
  new.final_currency_code := v_quote.currency_code;
  new.scheduled_at := coalesce(new.scheduled_at, v_request.scheduled_at, now());

  if not v_service then
    if v_quote.expires_at <= now() then
      raise exception 'quote % has expired', v_quote.id using errcode = '22023';
    end if;
    if exists (select 1 from public.jobs where quote_id = new.quote_id) then
      raise exception 'quote % has already been used to create a job', v_quote.id using errcode = '23505';
    end if;
    new.status := 'requested';
    new.driver_id := null;
    new.vehicle_id := null;
    new.accepted_at := null;
    new.started_at := null;
    new.completed_at := null;
    new.cancelled_at := null;
    new.payment_status := 'pending';
    new.cancellation_policy_applied := null;
    new.cancellation_fee := 0;
    new.actual_duration_min := null;
    new.actual_distance_km := null;
    new.dispatch_attempts := 0;
    new.last_dispatched_at := null;
  end if;

  perform private.redeem_quote_promo(v_quote.id, new.customer_id, new.id);
  return new;
end;
$$;

comment on function private.prepare_job_insert() is
  'Derives job terms from the quote and atomically redeems a still-valid promo.';
