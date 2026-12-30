-- 0229_payout_confirmation_and_reconciliation.sql
--
--   1. A payout was marked completed, and the wallet debited, as soon as the
--      gateway accepted it. It now stays 'processing' until the gateway
--      confirms the money arrived (webhook, automatic recheck, or staff).
--   2. A retry reused the first order reference, which gateways refuse. Every
--      attempt now has its own.
--   3. Payments, top-ups, withdrawals and payouts left open by a lost webhook
--      are rechecked every two minutes by scheduled-payment-reconcile.
--   4. Staff can see customers who were charged twice and gateway events that
--      could not be applied.

alter table public.payouts
  add column if not exists order_reference text,
  add column if not exists attempt integer not null default 0;

create unique index if not exists payouts_order_reference_key
  on public.payouts (order_reference) where order_reference is not null;

comment on column public.payouts.order_reference is
  'Our reference for the current transfer attempt, as sent to the gateway.';

create or replace function private.enforce_payouts_immutability()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_mutable text[] := array[
    'status', 'completed_at', 'failure_reason', 'provider_reference', 'updated_at',
    'hold_reason', 'held_by', 'held_at', 'order_reference', 'attempt'
  ];
begin
  if tg_op = 'DELETE' then
    raise exception 'payouts are append-only; rows cannot be deleted'
      using errcode = '42501';
  end if;

  -- The gateway may be chosen until the money is sent.
  if old.status = 'pending' then
    v_mutable := v_mutable || 'payment_provider_id'::text;
  end if;

  if (to_jsonb(new) - v_mutable) is distinct from (to_jsonb(old) - v_mutable) then
    raise exception 'payout financial terms are immutable'
      using errcode = '42501';
  end if;

  if new.status is distinct from old.status and not (
    (old.status = 'pending' and new.status in ('processing', 'completed', 'failed', 'cancelled', 'on_hold'))
    or (old.status = 'on_hold' and new.status in ('pending', 'cancelled'))
    or (old.status = 'processing' and new.status in ('completed', 'failed', 'cancelled'))
    or (old.status = 'failed' and new.status = 'pending')
  ) then
    if old.status = 'on_hold' then
      raise exception 'payout % is on hold; release it before paying', old.id using errcode = '23514';
    end if;
    raise exception 'illegal payout status transition: % -> %', old.status, new.status
      using errcode = '23514';
  end if;

  return new;
end;
$$;

-- Takes a pending payout for sending. Only one caller can succeed, so two
-- staff members (or two clicks) never send it twice.
create or replace function public.payout_claim(p_payout_id uuid, p_provider_code text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payout   public.payouts%rowtype;
  v_provider uuid;
  v_ref      text;
begin
  perform private.require_service();
  select * into v_payout from public.payouts where id = p_payout_id for update;
  if not found or v_payout.status <> 'pending' then
    return null;
  end if;

  select pp.id into v_provider
    from public.payment_providers pp
   where pp.code = p_provider_code
   order by (pp.id = v_payout.payment_provider_id) desc nulls last, pp.is_active desc
   limit 1;
  if v_provider is null then
    raise exception 'unknown payment provider %', p_provider_code using errcode = '22023';
  end if;

  -- Alphanumeric, 20 characters, the longest every gateway accepts.
  v_ref := upper(replace(p_payout_id::text, '-', ''));
  v_ref := 'PO' || case when v_payout.attempt = 0 then left(v_ref, 18)
                        else left(v_ref, 15) || 'R' || lpad((v_payout.attempt % 100)::text, 2, '0') end;

  update public.payouts
     set status = 'processing', payment_provider_id = v_provider,
         order_reference = v_ref, provider_reference = null, failure_reason = null
   where id = p_payout_id;
  return v_ref;
end;
$$;

-- Ends a payout that is being sent. A late or repeated answer changes nothing;
-- the returned status tells the caller what the payout really is.
create or replace function public.payout_finish(
  p_payout_id uuid,
  p_status text,
  p_provider_reference text default null,
  p_reason text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payout public.payouts%rowtype;
begin
  if not (private.is_service_context() or public.has_permission('process_payouts')) then
    raise exception 'process_payouts permission required' using errcode = '42501';
  end if;
  if p_status not in ('succeeded', 'failed') then
    raise exception 'unsupported terminal status %', p_status using errcode = '22023';
  end if;

  select * into v_payout from public.payouts where id = p_payout_id for update;
  if not found then
    raise exception 'payout % not found', p_payout_id using errcode = 'P0002';
  end if;
  if v_payout.status <> 'processing' then
    return v_payout.status;
  end if;

  if p_status = 'succeeded' then
    update public.payouts
       set provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
           failure_reason = null
     where id = p_payout_id;
    perform public.execute_payout(p_payout_id);
    return 'completed';
  end if;

  update public.payouts
     set status = 'failed',
         provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
         failure_reason = coalesce(nullif(btrim(p_reason), ''), 'The gateway did not deliver the money')
   where id = p_payout_id;
  update public.payout_batches b
     set status = 'partial', completed_at = now()
   where b.id = v_payout.batch_id
     and not exists (
       select 1 from public.payouts p
        where p.batch_id = b.id and p.status in ('pending', 'processing', 'on_hold')
     );
  return 'failed';
end;
$$;

-- As in 0166, plus the attempt number that gives the retry its own reference.
create or replace function public.admin_retry_payout(p_payout_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_payout_admin();
  update public.payouts
     set status = 'pending', failure_reason = null, provider_reference = null,
         order_reference = null, attempt = attempt + 1
   where id = p_payout_id and status = 'failed';
  if not found then
    raise exception 'only failed payouts can be retried' using errcode = '23514';
  end if;
  update public.payout_batches b
     set status = 'processing', failure_reason = null
   where b.id = (select batch_id from public.payouts where id = p_payout_id)
     and b.status in ('failed', 'partial');
end;
$$;

revoke all on function public.payout_claim(uuid, text) from public, anon, authenticated;
grant execute on function public.payout_claim(uuid, text) to service_role;
revoke all on function public.payout_finish(uuid, text, text, text) from public, anon;
grant execute on function public.payout_finish(uuid, text, text, text) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Money problems that need a person
-- ----------------------------------------------------------------------------
create or replace function public.admin_payment_alerts()
returns table (
  kind text, payment_id uuid, job_id uuid, amount numeric, currency_code char(3),
  message text, happened_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (public.has_permission('view_all_payments') or public.has_permission('manage_payments')
          or public.has_permission('process_refunds')) then
    raise exception 'view_all_payments permission required' using errcode = '42501';
  end if;

  return query
  select 'charged_twice'::text, p.id, p.job_id, p.amount, p.currency_code,
         'The job was already paid'::text, coalesce(p.completed_at, p.created_at)
    from public.payments p
   where p.payment_type = 'charge' and p.provider_status = 'succeeded'
     and private.is_duplicate_charge(p.job_id, p.id)
     and coalesce((select sum(r.amount) from public.refunds r
                    where r.payment_id = p.id and r.status <> 'failed'), 0) < p.amount
  union all
  -- Recent failures may still be redelivered by the gateway.
  select 'gateway_event'::text, null::uuid, null::uuid, null::numeric, null::char(3),
         w.event_type || ' ' || coalesce(w.provider_reference, '') || ': '
           || coalesce(w.processing_error, 'not applied'), w.received_at
    from public.payment_webhooks w
   where w.processing_status = 'error'
     and w.received_at between now() - interval '30 days' and now() - interval '1 hour'
   order by 7 desc
   limit 50;
end;
$$;

revoke all on function public.admin_payment_alerts() from public, anon;
grant execute on function public.admin_payment_alerts() to authenticated;

-- ----------------------------------------------------------------------------
-- Automatic recheck
-- ----------------------------------------------------------------------------
create or replace function private.has_open_gateway_requests()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.payments p
                  where p.payment_type = 'charge' and p.provider_status = 'pending'
                    and p.created_at between now() - interval '7 days' and now() - interval '1 minute')
      or exists (select 1 from public.wallet_topups t
                  where t.status = 'pending'
                    and t.created_at between now() - interval '7 days' and now() - interval '1 minute')
      or exists (select 1 from public.wallet_withdrawals w
                  where w.status in ('pending', 'processing')
                    and w.created_at between now() - interval '7 days' and now() - interval '1 minute')
      or exists (select 1 from public.payouts p
                  where p.status = 'processing'
                    and p.updated_at between now() - interval '7 days' and now() - interval '1 minute');
$$;

-- Calls one of the scheduled-* Edge Functions. The URL comes from
-- edge_function_config, or from the project URL kept in Vault.
create or replace function private.invoke_scheduled_function(p_function_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url    text;
  v_secret text;
begin
  select nullif(btrim(cfg.url), '') into v_url
    from public.edge_function_config cfg
   where cfg.function_name = p_function_name and cfg.is_active;
  if v_url is null then
    v_url := rtrim(nullif(btrim(coalesce(
      public.get_vault_secret('safeshift_project_url'),
      public.get_vault_secret('SUPABASE_URL'))), ''), '/') || '/functions/v1/' || p_function_name;
  end if;
  v_secret := nullif(btrim(public.get_vault_secret('CRON_SECRET')), '');
  if v_url is null or v_secret is null then
    -- Shown in the database log.
    raise warning '% was not called: the project URL or CRON_SECRET is missing from Vault', p_function_name;
    return;
  end if;

  perform net.http_post(
    url := v_url,
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', v_secret),
    timeout_milliseconds := 60000
  );
end;
$$;

create or replace function private.invoke_payment_reconcile()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.has_open_gateway_requests() then
    perform private.invoke_scheduled_function('scheduled-payment-reconcile');
  end if;
end;
$$;

revoke all on function private.has_open_gateway_requests() from public, anon, authenticated;
revoke all on function private.invoke_scheduled_function(text) from public, anon, authenticated;
revoke all on function private.invoke_payment_reconcile() from public, anon, authenticated;

-- seed-configuration.sql repeats these: it clears every safeshift_ job first.
select cron.schedule(
  'safeshift_payment_reconcile',
  '*/2 * * * *',
  $$select private.invoke_payment_reconcile();$$
);

-- safeshift_retention deletes rows only. Expired export files live in Storage,
-- which only the Edge Function can clean.
select cron.schedule(
  'safeshift_storage_retention',
  '30 5 * * *',
  $$select private.invoke_scheduled_function('scheduled-retention');$$
);
