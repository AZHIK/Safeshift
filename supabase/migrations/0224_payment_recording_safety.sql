-- 0224_payment_recording_safety.sql
--
-- Closes the ways a customer could be charged without the payment being
-- recorded:
--   1. The platform account that receives commission is guaranteed to exist.
--   2. A charge is refused before any prompt is sent when no commission rule
--      applies to the job, because recording it would fail afterwards.
--   3. A gateway-confirmed success replaces an earlier 'failed' status. When
--      the gateway times out, the prompt may still reach the phone.
--   4. A second successful charge for a paid job is recorded for refund and
--      never credits the driver or the platform again.
--   5. A webhook whose processing failed is processed again when redelivered.

do $$
declare
  v_platform constant uuid := '00000000-0000-4000-8000-000000000000';
  v_country uuid;
begin
  if not exists (select 1 from auth.users where id = v_platform) then
    insert into auth.users (
      instance_id, id, aud, role, email, email_confirmed_at,
      created_at, updated_at, raw_app_meta_data, raw_user_meta_data,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token, reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000', v_platform, 'authenticated', 'authenticated',
      'platform@safeshift.local', now(), now(), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{"full_name":"SafeShift Platform"}'::jsonb,
      '', '', '', '', '', '', '', ''
    );
  end if;

  select id into v_country from public.countries where btrim(iso_code) = 'TZ' limit 1;

  insert into public.profiles (
    id, primary_role, full_name, display_name, email, email_verified,
    default_country_id, is_active
  ) values (
    v_platform, 'admin', 'SafeShift Platform', 'SafeShift Platform',
    'platform@safeshift.local', true, v_country, true
  )
  on conflict (id) do nothing;
end $$;

create or replace function private.job_has_commission(p_job_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.resolve_commission_rule(p_job_id) is not null
      or exists (
        select 1
          from public.jobs j
          join public.fleets f on f.id = private.driver_fleet(j.driver_id)
         where j.id = p_job_id and f.commission_rate_override is not null
      );
$$;

revoke all on function private.job_has_commission(uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.job_payment_initiate(p_job_id uuid, p_provider_code text, p_amount numeric DEFAULT NULL::numeric, p_idempotency_key text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb, p_payment_method_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_job      public.jobs%rowtype;
  v_quote    public.quotes%rowtype;
  v_provider public.payment_providers%rowtype;
  v_method   public.payment_methods%rowtype;
  v_existing uuid;
  v_payment  uuid;
  v_reference text;
begin
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency key is required' using errcode = '22023';
  end if;

  select * into v_job from public.jobs where id = p_job_id for update;
  if not found then
    raise exception 'job % not found', p_job_id using errcode = 'P0002';
  end if;

  if not (private.is_service_context() or auth.uid() = v_job.customer_id) then
    raise exception 'only the job customer may initiate payment for job %', p_job_id
      using errcode = '42501';
  end if;

  if v_job.status not in ('delivered', 'completed') then
    raise exception 'job % is not payable in status %', p_job_id, v_job.status
      using errcode = '23514';
  end if;

  if v_job.payment_status <> 'pending' then
    raise exception 'job % is already %', p_job_id, v_job.payment_status
      using errcode = '23514';
  end if;

  select * into v_quote from public.quotes where id = v_job.quote_id;
  if not found then
    raise exception 'quote for job % not found', p_job_id using errcode = 'P0002';
  end if;

  if p_amount is not null and p_amount <> coalesce(v_job.final_amount, v_quote.total) then
    raise exception 'payment amount % does not match job fare %', p_amount, coalesce(v_job.final_amount, v_quote.total)
      using errcode = '23514';
  end if;

  select * into v_provider
    from public.payment_providers pp
   where pp.code = p_provider_code
     and pp.is_active
     and pp.country_id = (select c.country_id from public.cities c where c.id = v_job.city_id);

  if not found then
    raise exception 'payment provider % not found or inactive for this job country', p_provider_code
      using errcode = 'P0002';
  end if;

  if p_payment_method_id is not null then
    select * into v_method
      from public.payment_methods pm
     where pm.id = p_payment_method_id
       and pm.profile_id = v_job.customer_id
       and pm.provider_id = v_provider.id
       and pm.is_active;

    if not found then
      raise exception 'payment method % is not active or does not belong to the customer',
        p_payment_method_id
        using errcode = '42501';
    end if;
  end if;

  select p.id into v_existing
    from public.payments p
   where p.job_id = p_job_id
     and p.payment_type = 'charge'
     and p.metadata ->> 'idempotency_key' = p_idempotency_key
   order by p.created_at desc
   limit 1;

  if v_existing is not null then
    return v_existing;
  end if;

  if v_job.driver_id is null or not private.job_has_commission(p_job_id) then
    raise exception 'payments are not set up: no commission rule applies to job %', p_job_id
      using errcode = '23514';
  end if;

  v_reference := 'init:' || replace(gen_random_uuid()::text, '-', '');

  insert into public.payments (
    job_id, customer_id, provider_id, payment_method_id, amount, currency_code,
    provider_reference, provider_status, payment_type, metadata
  ) values (
    p_job_id, v_job.customer_id, v_provider.id, p_payment_method_id,
    coalesce(v_job.final_amount, v_quote.total), v_quote.currency_code,
    v_reference, 'pending', 'charge',
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object(
      'idempotency_key', p_idempotency_key,
      'provider_code', p_provider_code,
      'initiated_by', 'edge_function'
    )
  )
  returning id into v_payment;

  insert into public.job_events (job_id, event_type, actor_id, details)
  values (
    p_job_id, 'note', v_job.customer_id,
    jsonb_build_object(
      'payment_id', v_payment,
      'provider_code', p_provider_code,
      'stage', 'payment_initiated'
    )
  );

  return v_payment;
end;
$function$;

CREATE OR REPLACE FUNCTION private.enforce_payments_immutability()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_new_core jsonb;
  v_old_core jsonb;
begin
  if tg_op = 'DELETE' then
    raise exception 'payments are append-only; rows cannot be deleted'
      using errcode = '42501';
  end if;

  v_new_core := to_jsonb(new) - array[
    'provider_status', 'provider_reference', 'completed_at',
    'failure_reason', 'failure_code', 'updated_at'
  ];
  v_old_core := to_jsonb(old) - array[
    'provider_status', 'provider_reference', 'completed_at',
    'failure_reason', 'failure_code', 'updated_at'
  ];

  if v_new_core is distinct from v_old_core then
    raise exception 'payment identity and financial terms are immutable'
      using errcode = '42501';
  end if;

  -- The gateway confirmed a charge that was first recorded as failed.
  if old.provider_status in ('failed', 'cancelled') and new.provider_status = 'succeeded' then
    return new;
  end if;

  if old.provider_status <> 'pending' then
    if new.provider_reference is distinct from old.provider_reference then
      raise exception 'provider_reference is immutable after a payment is terminal'
        using errcode = '42501';
    end if;
    raise exception 'payment status can only move once from pending to a terminal state'
      using errcode = '23514';
  end if;

  if new.provider_status = 'pending' then
    -- The provider reference may be attached after the initiate call. The core
    -- identity/financial fields were already checked above.
    return new;
  end if;

  if new.provider_status not in ('succeeded', 'failed', 'cancelled') then
    raise exception 'payment status can only move once from pending to a terminal state'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.job_pay_complete(p_payment_id uuid, p_provider_reference text, p_provider_status text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_payment public.payments%rowtype;
  v_job     public.jobs%rowtype;
  v_quote   public.quotes%rowtype;
  v_ledger  public.commission_ledger%rowtype;
  v_tax     numeric(14,2);
begin
  if p_provider_status not in ('succeeded', 'failed', 'cancelled') then
    raise exception 'unsupported terminal provider status: %', p_provider_status
      using errcode = '22023';
  end if;

  if not (
    private.is_service_context()
    or public.has_permission('manage_payments')
  ) then
    raise exception 'manage_payments permission required' using errcode = '42501';
  end if;

  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'payment % not found', p_payment_id using errcode = 'P0002';
  end if;

  if v_payment.provider_status <> 'pending' then
    if v_payment.provider_status = p_provider_status then
      return p_payment_id;
    end if;
    -- Only a confirmed success may replace an earlier failure.
    if not (v_payment.provider_status in ('failed', 'cancelled') and p_provider_status = 'succeeded') then
      raise exception 'payment % is already terminal with status %',
      p_payment_id, v_payment.provider_status using errcode = '23514';
    end if;
  end if;

  update public.payments
     set provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
         provider_status = p_provider_status,
         completed_at = now(),
         failure_reason = case when p_provider_status = 'failed' then 'provider reported failure' else null end
   where id = p_payment_id;

  if p_provider_status <> 'succeeded' then
    return p_payment_id;
  end if;

  select * into v_job from public.jobs where id = v_payment.job_id for update;
  if not found then
    raise exception 'job for payment % not found', p_payment_id using errcode = 'P0002';
  end if;

  if v_job.payment_status <> 'pending' then
    -- Already paid (cash or another charge): this money must go back.
    insert into public.dead_letter_queue (function_name, payload, error_message)
    values (
      'job_pay_complete',
      jsonb_build_object('payment_id', p_payment_id, 'job_id', v_job.id,
        'amount', v_payment.amount, 'currency_code', v_payment.currency_code),
      'customer charged for a job that was already ' || v_job.payment_status || '; refund this payment'
    );
    insert into public.job_events (job_id, event_type, actor_id, details)
    values (v_job.id, 'note', v_job.customer_id,
      jsonb_build_object('payment_id', p_payment_id, 'amount', v_payment.amount,
        'stage', 'duplicate_payment_needs_refund'));
    return p_payment_id;
  end if;

  select * into v_quote from public.quotes where id = v_job.quote_id;
  if not found then
    raise exception 'quote for job % not found', v_job.id using errcode = 'P0002';
  end if;

  update public.jobs
     set payment_status = 'paid',
         final_amount = v_payment.amount,
         final_currency_code = v_payment.currency_code,
         payment_method = coalesce(
           (select pm.method_type from public.payment_methods pm where pm.id = v_payment.payment_method_id),
           v_job.payment_method
         )
   where id = v_job.id;

  if v_quote.promo_code_id is not null
     and not exists (select 1 from public.promo_redemptions pr where pr.job_id = v_job.id)
  then
    insert into public.promo_redemptions (
      promo_code_id, profile_id, job_id, discount_amount, currency_code,
      redeemed_at, created_at
    ) values (
      v_quote.promo_code_id, v_job.customer_id, v_job.id,
      v_quote.promo_discount, v_quote.currency_code, now(), now()
    );
  end if;

  perform public.calculate_and_record_commission(v_job.id);
  v_tax := public.apply_withholding_tax(v_job.id);

  select * into v_ledger
    from public.commission_ledger
   where job_id = v_job.id
   order by calculated_at desc
   limit 1;

  perform private.wallet_post(
    v_job.customer_id, -v_payment.amount, v_payment.currency_code,
    'payment', 'job', v_job.id, 'Customer payment for job', false, true
  );

  if v_ledger.driver_net_earning > 0 then
    perform private.wallet_post(
      v_ledger.driver_id, v_ledger.driver_net_earning, v_payment.currency_code,
      'driver_earning', 'job', v_job.id, 'Driver earning for job', false, false
    );
  end if;

  if v_ledger.commission_amount > 0 then
    perform private.wallet_post(
      '00000000-0000-4000-8000-000000000000',
      v_ledger.commission_amount, v_payment.currency_code,
      'commission_deduction', 'job', v_job.id, 'Platform commission', false, false
    );
  end if;

  insert into public.job_status_history (
    job_id, from_status, to_status, changed_by, reason
  ) values (
    v_job.id, null, v_job.status, v_job.customer_id,
    'Payment captured by provider webhook'
  );

  insert into public.job_events (job_id, event_type, actor_id, details)
  values (
    v_job.id, 'note', v_job.customer_id,
    jsonb_build_object(
      'payment_id', p_payment_id,
      'provider_reference', v_payment.provider_reference,
      'amount', v_payment.amount,
      'currency_code', v_payment.currency_code,
      'commission_amount', v_ledger.commission_amount,
      'withholding_tax_amount', v_tax,
      'stage', 'payment_completed'
    )
  );

  return p_payment_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_topup_complete(p_topup_id uuid, p_provider_reference text, p_status text, p_failure_reason text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_topup public.wallet_topups;
begin
  if not (private.is_service_context() or public.has_permission('manage_payments')) then
    raise exception 'manage_payments permission required' using errcode = '42501';
  end if;
  if p_status not in ('succeeded', 'failed', 'cancelled') then
    raise exception 'unsupported terminal status %', p_status using errcode = '22023';
  end if;

  select * into v_topup from public.wallet_topups where id = p_topup_id for update;
  if not found then
    raise exception 'top-up % not found', p_topup_id using errcode = 'P0002';
  end if;

  if v_topup.status <> 'pending'
     and not (v_topup.status in ('failed', 'cancelled') and p_status = 'succeeded')
  then
    -- Already finished: replayed webhooks are a no-op.
    return v_topup.status;
  end if;

  update public.wallet_topups
     set status = p_status,
         provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
         failure_reason = case when p_status = 'succeeded' then null
                               else coalesce(p_failure_reason, 'provider reported ' || p_status) end,
         completed_at = now()
   where id = p_topup_id;

  if p_status = 'succeeded' then
    perform private.wallet_post(
      v_topup.profile_id, v_topup.amount, v_topup.currency_code,
      'topup', 'wallet_topup', v_topup.id,
      case when v_topup.fleet_id is not null then 'Fleet wallet top-up' else 'Wallet top-up' end,
      false, false
    );
  end if;

  return p_status;
end;
$function$;

CREATE OR REPLACE FUNCTION private.enforce_payment_webhook_immutability()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_new_core jsonb;
  v_old_core jsonb;
begin
  if tg_op = 'DELETE' then
    raise exception 'payment_webhooks are append-only; rows cannot be deleted'
      using errcode = '42501';
  end if;

  v_new_core := to_jsonb(new) - array['processing_status', 'processing_error', 'processed_at'];
  v_old_core := to_jsonb(old) - array['processing_status', 'processing_error', 'processed_at'];

  if v_new_core is distinct from v_old_core then
    raise exception 'webhook payload, provider reference and partition key are immutable'
      using errcode = '42501';
  end if;

  -- A failed delivery may be opened again for another try.
  if old.processing_status = 'error' and new.processing_status = 'pending' then
    return new;
  end if;

  if old.processing_status <> 'pending'
     or new.processing_status not in ('processed', 'ignored', 'error')
  then
    raise exception 'webhook processing status can only move once from pending'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_payment_webhook(p_provider_id uuid, p_event_type text, p_event_id text, p_provider_reference text, p_payload jsonb, p_signature_header text)
 RETURNS TABLE(webhook_id bigint, duplicate boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_inserted integer;
  v_webhook_id bigint;
begin
  if not private.is_service_context() then
    raise exception 'service role required' using errcode = '42501';
  end if;
  if p_event_id is null or length(btrim(p_event_id)) = 0 then
    raise exception 'event_id is required' using errcode = '22023';
  end if;
  if p_event_type is null or length(btrim(p_event_type)) = 0 then
    raise exception 'event_type is required' using errcode = '22023';
  end if;
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'payload must be a JSON object' using errcode = '22023';
  end if;

  insert into public.payment_webhook_events (provider_id, event_id)
  values (p_provider_id, btrim(p_event_id))
  on conflict (provider_id, event_id) do nothing;

  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then
    -- A delivery whose processing failed gets another chance.
    update public.payment_webhooks w
       set processing_status = 'pending', processing_error = null, processed_at = null
     where w.provider_id = p_provider_id
       and w.event_id = btrim(p_event_id)
       and w.processing_status = 'error'
    returning w.id into v_webhook_id;
    if v_webhook_id is not null then
      webhook_id := v_webhook_id;
      duplicate := false;
      return next;
      return;
    end if;

    webhook_id := null;
    duplicate := true;
    return next;
    return;
  end if;

  insert into public.payment_webhooks (
    provider_id,
    event_type,
    event_id,
    provider_reference,
    payload,
    signature_header,
    signature_valid,
    processing_status
  ) values (
    p_provider_id,
    p_event_type,
    btrim(p_event_id),
    p_provider_reference,
    p_payload,
    p_signature_header,
    true,
    'pending'
  )
  returning id into v_webhook_id;

  webhook_id := v_webhook_id;
  duplicate := false;
  return next;
end;
$function$;
