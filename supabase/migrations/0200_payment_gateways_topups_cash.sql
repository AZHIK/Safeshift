-- ============================================================================
-- SafeShift — Migration 0200
-- Switchable payment gateways, wallet top-ups, and cash fares.
--
-- 1. payment_providers gets is_default: the provider used in a country when
--    the caller does not name one. Admins switch providers by moving the
--    default (and the is_active flag) in the console; no app release needed.
-- 2. ClickPesa and Snippe are registered for Tanzania, inactive until their
--    credentials are in Vault and an admin turns them on.
-- 3. wallet_topups: drivers and fleet owners load money into their wallet
--    through the active gateway. The gateway webhook credits the wallet.
-- 4. job_record_cash_payment: the driver confirms the customer paid the fare
--    in cash. The driver already holds the money, so nothing is credited to
--    them; the platform commission is debited from the wallet that the
--    driver's earnings belong to (the fleet owner's for a fleet driver, the
--    driver's own otherwise). The wallet may go negative: that is a debt the
--    next top-up settles.
-- 5. Payout batches skip cash jobs: their earnings were collected in hand.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Default provider per country
-- ----------------------------------------------------------------------------
alter table public.payment_providers
  add column if not exists is_default boolean not null default false,
  add column if not exists supports_collections boolean not null default true;

comment on column public.payment_providers.is_default is
  'The provider used for payments and top-ups in this country when none is named. At most one per country.';
comment on column public.payment_providers.supports_collections is
  'Whether customers, drivers and fleets can pay in through this provider.';

create unique index if not exists payment_providers_one_default_per_country
  on public.payment_providers (country_id) where is_default;

-- Keep the current behaviour where a country already had an active provider:
-- the oldest active provider that can collect becomes the default.
update public.payment_providers pp
   set is_default = true
 where pp.id in (
   select distinct on (p.country_id) p.id
     from public.payment_providers p
    where p.is_active
      and not exists (
        select 1 from public.payment_providers d
         where d.country_id = p.country_id and d.is_default
      )
    order by p.country_id, (p.code = 'selcom') desc, p.created_at
 );

-- The provider to use for a country: the named one when given (must be
-- active), else the default, else the oldest active collecting provider.
create or replace function private.resolve_payment_provider(p_country_id uuid, p_code text default null)
returns public.payment_providers
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_provider public.payment_providers;
begin
  if p_code is not null and btrim(p_code) <> '' then
    select * into v_provider from public.payment_providers
     where country_id = p_country_id and code = btrim(p_code) and is_active and supports_collections;
    if not found then
      raise exception 'payment provider % is not active in this country', p_code using errcode = 'P0002';
    end if;
    return v_provider;
  end if;

  select * into v_provider from public.payment_providers
   where country_id = p_country_id and is_active and supports_collections
   order by is_default desc, created_at
   limit 1;
  if not found then
    raise exception 'no active payment provider in this country' using errcode = 'P0002';
  end if;
  return v_provider;
end;
$$;

revoke all on function private.resolve_payment_provider(uuid, text) from public, anon, authenticated;

-- The provider code the apps should use for a job (read by payment-initiate).
create or replace function public.payment_provider_for_job(p_job_id uuid, p_code text default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_country uuid;
begin
  if not private.is_service_context() then
    raise exception 'service role required' using errcode = '42501';
  end if;
  select c.country_id into v_country
    from public.jobs j join public.cities c on c.id = j.city_id
   where j.id = p_job_id;
  if v_country is null then
    raise exception 'job % not found', p_job_id using errcode = 'P0002';
  end if;
  return (private.resolve_payment_provider(v_country, p_code)).code;
end;
$$;

revoke all on function public.payment_provider_for_job(uuid, text) from public, anon, authenticated;
grant execute on function public.payment_provider_for_job(uuid, text) to service_role;

-- ----------------------------------------------------------------------------
-- 2. ClickPesa and Snippe for Tanzania (inactive until configured)
-- ----------------------------------------------------------------------------
insert into public.payment_providers (
  country_id, code, name, provider_type, webhook_secret_reference,
  supports_refunds, supports_partial_refunds, supports_payouts, supports_collections,
  config, is_active, is_default
)
select c.id, v.code, v.name, 'mobile_money_aggregator', v.secret_ref,
       false, false, true, true, v.config::jsonb, false, false
  from public.countries c
 cross join (values
   ('clickpesa', 'ClickPesa', 'CLICKPESA_CHECKSUM_KEY',
    '{"collection":"ussd_push","docs":"https://docs.clickpesa.com"}'),
   ('snippe', 'Snippe', 'SNIPPE_WEBHOOK_SECRET',
    '{"collection":"mobile_money","docs":"https://docs.snippe.sh"}')
 ) as v(code, name, secret_ref, config)
 where c.iso_code = 'TZ'
on conflict (country_id, code) do nothing;

-- ----------------------------------------------------------------------------
-- 3. Wallet top-ups
-- ----------------------------------------------------------------------------
create table if not exists public.wallet_topups (
  id                 uuid primary key default gen_random_uuid(),
  profile_id         uuid not null references public.profiles (id) on delete restrict,
  fleet_id           uuid references public.fleets (id) on delete restrict,
  provider_id        uuid not null references public.payment_providers (id) on delete restrict,
  amount             numeric(14,2) not null,
  currency_code      char(3) not null references public.currencies (code) on update cascade on delete restrict,
  phone              text not null,
  order_reference    text not null,
  provider_reference text,
  status             text not null default 'pending',
  failure_reason     text,
  idempotency_key    text not null,
  created_by         uuid not null references public.profiles (id) on delete restrict,
  completed_at       timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),

  constraint wallet_topups_amount_check check (amount > 0),
  constraint wallet_topups_status_check check (status in ('pending', 'succeeded', 'failed', 'cancelled')),
  constraint wallet_topups_order_reference_check check (order_reference ~ '^[A-Z0-9]{6,20}$'),
  constraint wallet_topups_order_reference_key unique (order_reference),
  constraint wallet_topups_idempotency_key unique (created_by, idempotency_key),
  constraint wallet_topups_completed_check check (status = 'pending' or completed_at is not null)
);

create unique index if not exists wallet_topups_provider_reference_key
  on public.wallet_topups (provider_id, provider_reference) where provider_reference is not null;
create index if not exists wallet_topups_profile_idx on public.wallet_topups (profile_id, created_at desc);

comment on table public.wallet_topups is
  'Money a driver or fleet owner loads into their wallet through a payment gateway. Credited to the wallet by the gateway webhook.';
comment on column public.wallet_topups.profile_id is
  'The wallet credited: the driver, or the fleet owner when fleet_id is set.';

create trigger trg_wallet_topups_updated_at
  before update on public.wallet_topups
  for each row execute function public.set_updated_at();

alter table public.wallet_topups enable row level security;

create policy wallet_topups_select_own_or_staff
  on public.wallet_topups for select to authenticated
  using (
    profile_id = (select auth.uid())
    or created_by = (select auth.uid())
    or (select public.has_permission('view_all_wallets'))
  );

revoke all on public.wallet_topups from anon;
revoke insert, update, delete on public.wallet_topups from authenticated;
grant select on public.wallet_topups to authenticated;
grant all on public.wallet_topups to service_role;

-- Who may top up, and which wallet: a driver tops up their own wallet; a
-- fleet owner (or staff with manage_fleets) tops up the fleet owner's wallet.
create or replace function public.wallet_topup_create(
  p_amount numeric,
  p_phone text,
  p_idempotency_key text,
  p_provider_code text default null,
  p_fleet_id uuid default null
)
returns table (topup_id uuid, order_reference text, provider_code text, currency_code char(3), amount numeric)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid      uuid := auth.uid();
  v_profile  uuid;
  v_country  uuid;
  v_fleet    public.fleets;
  v_provider public.payment_providers;
  v_currency char(3);
  v_existing public.wallet_topups;
  v_id       uuid := gen_random_uuid();
  v_ref      text;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency key is required' using errcode = '22023';
  end if;
  if p_amount is null or p_amount < 1000 or p_amount > 5000000 then
    raise exception 'top-up amount must be between 1,000 and 5,000,000' using errcode = '22023';
  end if;
  if p_amount <> round(p_amount) then
    raise exception 'top-up amount must be a whole number' using errcode = '22023';
  end if;
  if p_phone is null or p_phone !~ '^\+?[0-9]{9,15}$' then
    raise exception 'a valid mobile money number is required' using errcode = '22023';
  end if;

  select * into v_existing from public.wallet_topups t
   where t.created_by = v_uid and t.idempotency_key = btrim(p_idempotency_key);
  if found then
    return query
      select v_existing.id, v_existing.order_reference,
             (select pp.code from public.payment_providers pp where pp.id = v_existing.provider_id),
             v_existing.currency_code, v_existing.amount;
    return;
  end if;

  if p_fleet_id is not null then
    v_fleet := private.fleet_require(p_fleet_id, 'view_fleet_earnings');
    if v_fleet.owner_profile_id is null then
      raise exception 'fleet has no owner to hold its wallet' using errcode = '23514';
    end if;
    v_profile := v_fleet.owner_profile_id;
    v_country := v_fleet.country_id;
  else
    select d.id, d.country_id into v_profile, v_country from public.drivers d where d.id = v_uid;
    if v_profile is null then
      raise exception 'only drivers and fleet owners can top up a wallet' using errcode = '42501';
    end if;
  end if;

  v_provider := private.resolve_payment_provider(v_country, p_provider_code);

  select cur.code into v_currency
    from public.countries c join public.currencies cur on cur.id = c.default_currency_id
   where c.id = v_country;
  if v_currency is null then
    raise exception 'country has no default currency' using errcode = 'P0002';
  end if;

  -- Alphanumeric, at most 20 characters: the strictest gateway limit (ClickPesa).
  v_ref := 'TU' || upper(substr(replace(v_id::text, '-', ''), 1, 18));

  insert into public.wallet_topups (
    id, profile_id, fleet_id, provider_id, amount, currency_code, phone,
    order_reference, status, idempotency_key, created_by
  ) values (
    v_id, v_profile, p_fleet_id, v_provider.id, p_amount, v_currency, p_phone,
    v_ref, 'pending', btrim(p_idempotency_key), v_uid
  );

  return query select v_id, v_ref, v_provider.code, v_currency, p_amount;
end;
$$;

comment on function public.wallet_topup_create(numeric, text, text, text, uuid) is
  'Records a pending wallet top-up for the calling driver, or for a fleet the caller owns. The wallet-topup-initiate Edge Function then asks the gateway to collect it.';

revoke all on function public.wallet_topup_create(numeric, text, text, text, uuid) from public, anon;
grant execute on function public.wallet_topup_create(numeric, text, text, text, uuid) to authenticated, service_role;

-- Finishes a top-up once: credits the wallet on success. Idempotent.
create or replace function public.wallet_topup_complete(
  p_topup_id uuid,
  p_provider_reference text,
  p_status text,
  p_failure_reason text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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

  if v_topup.status <> 'pending' then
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
$$;

comment on function public.wallet_topup_complete(uuid, text, text, text) is
  'Moves a pending wallet top-up to its terminal status once and credits the wallet when it succeeded.';

revoke all on function public.wallet_topup_complete(uuid, text, text, text) from public, anon;
grant execute on function public.wallet_topup_complete(uuid, text, text, text) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Cash fares
-- ----------------------------------------------------------------------------

-- The wallet a driver's commission is charged to: the fleet owner's for a
-- fleet driver (fleet earnings belong to the fleet), the driver's otherwise.
create or replace function private.commission_wallet_profile(p_driver_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select f.owner_profile_id from public.fleets f where f.id = private.driver_fleet(p_driver_id)),
    p_driver_id
  );
$$;

revoke all on function private.commission_wallet_profile(uuid) from public, anon, authenticated;

create or replace function public.job_record_cash_payment(p_job_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_platform uuid := '00000000-0000-4000-8000-000000000000';
  v_job      public.jobs%rowtype;
  v_quote    public.quotes%rowtype;
  v_ledger   public.commission_ledger%rowtype;
  v_amount   numeric(14,2);
  v_wallet   uuid;
  v_payer    uuid;
  v_existing uuid;
begin
  select * into v_job from public.jobs where id = p_job_id for update;
  if not found then
    raise exception 'job % not found', p_job_id using errcode = 'P0002';
  end if;

  if not (
    private.is_service_context()
    or auth.uid() = v_job.driver_id
    or public.has_permission('manage_payments')
  ) then
    raise exception 'only the job driver can record a cash payment' using errcode = '42501';
  end if;

  if v_job.payment_status = 'paid' and v_job.payment_method = 'cash' then
    -- Already recorded: return the existing ledger row.
    select cl.id into v_existing from public.commission_ledger cl
     where cl.job_id = p_job_id order by cl.calculated_at desc limit 1;
    return v_existing;
  end if;

  if v_job.driver_id is null then
    raise exception 'job % has no driver', p_job_id using errcode = '23514';
  end if;
  if v_job.status not in ('delivered', 'completed') then
    raise exception 'cash can be recorded once the job is delivered (status is %)', v_job.status
      using errcode = '23514';
  end if;
  if v_job.payment_status <> 'pending' then
    raise exception 'job % payment is already %', p_job_id, v_job.payment_status
      using errcode = '23514';
  end if;
  -- A mobile money payment the customer already started must not be
  -- overtaken by a cash record (the fare would be collected twice).
  if exists (
    select 1 from public.payments p
     where p.job_id = p_job_id and p.payment_type = 'charge' and p.provider_status = 'pending'
  ) then
    raise exception 'job % has an electronic payment in progress', p_job_id using errcode = '23514';
  end if;

  select * into v_quote from public.quotes where id = v_job.quote_id;
  if not found then
    raise exception 'quote for job % not found', p_job_id using errcode = 'P0002';
  end if;
  v_amount := coalesce(v_job.final_amount, v_quote.total);

  update public.jobs
     set payment_status = 'paid',
         payment_method = 'cash',
         final_amount = v_amount,
         final_currency_code = v_quote.currency_code
   where id = p_job_id;

  if v_quote.promo_code_id is not null
     and not exists (select 1 from public.promo_redemptions pr where pr.job_id = p_job_id)
  then
    insert into public.promo_redemptions (
      promo_code_id, profile_id, job_id, discount_amount, currency_code, redeemed_at, created_at
    ) values (
      v_quote.promo_code_id, v_job.customer_id, p_job_id,
      v_quote.promo_discount, v_quote.currency_code, now(), now()
    );
  end if;

  perform public.calculate_and_record_commission(p_job_id);

  select * into v_ledger from public.commission_ledger
   where job_id = p_job_id order by calculated_at desc limit 1;

  v_payer := private.commission_wallet_profile(v_job.driver_id);

  if v_ledger.commission_amount > 0 then
    -- No balance check: the commission is owed whether or not the wallet
    -- holds it. A negative balance is a debt settled by the next top-up.
    v_wallet := private.wallet_post(
      v_payer, -v_ledger.commission_amount, v_quote.currency_code,
      'commission_deduction', 'job', p_job_id, 'Commission on cash fare', false, true
    );
    perform private.wallet_post(
      v_platform, v_ledger.commission_amount, v_quote.currency_code,
      'commission_deduction', 'job', p_job_id, 'Platform commission (cash fare)', false, false
    );
  end if;

  insert into public.job_status_history (job_id, from_status, to_status, changed_by, reason)
  values (p_job_id, null, v_job.status, coalesce(auth.uid(), v_job.driver_id), 'Cash payment recorded');

  insert into public.job_events (job_id, event_type, actor_id, details)
  values (
    p_job_id, 'note', coalesce(auth.uid(), v_job.driver_id),
    jsonb_build_object(
      'stage', 'cash_payment_recorded',
      'amount', v_amount,
      'currency_code', v_quote.currency_code,
      'commission_amount', v_ledger.commission_amount,
      'commission_wallet_profile_id', v_payer
    )
  );

  return v_ledger.id;
end;
$$;

comment on function public.job_record_cash_payment(uuid) is
  'The driver confirms the fare was paid in cash: marks the job paid by cash, records commission, and debits it from the driver''s wallet (the fleet owner''s for a fleet driver). The wallet may go negative.';

revoke all on function public.job_record_cash_payment(uuid) from public, anon;
grant execute on function public.job_record_cash_payment(uuid) to authenticated, service_role;

-- Wallet summary for the apps and the console: balance, and what is owed.
create or replace function public.my_wallet_summary(p_fleet_id uuid default null)
returns table (profile_id uuid, currency_code char(3), balance numeric, is_frozen boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_profile uuid := auth.uid();
  v_fleet   public.fleets;
  v_currency char(3);
begin
  if v_profile is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_fleet_id is not null then
    v_fleet := private.fleet_require(p_fleet_id, 'view_fleet_earnings', true);
    v_profile := v_fleet.owner_profile_id;
    select cur.code into v_currency from public.countries c
      join public.currencies cur on cur.id = c.default_currency_id where c.id = v_fleet.country_id;
  else
    select cur.code into v_currency from public.drivers d
      join public.countries c on c.id = d.country_id
      join public.currencies cur on cur.id = c.default_currency_id
     where d.id = v_profile;
  end if;

  return query
    select v_profile, coalesce(w.currency_code, v_currency), coalesce(w.cached_balance, 0), coalesce(w.is_frozen, false)
      from (select 1) one
      left join public.wallets w on w.profile_id = v_profile and w.currency_code = v_currency;
end;
$$;

revoke all on function public.my_wallet_summary(uuid) from public, anon;
grant execute on function public.my_wallet_summary(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 5. Payout batches skip cash jobs (the driver already holds the fare)
-- ----------------------------------------------------------------------------
create or replace function public.create_payout_batch(
  p_country_id uuid,
  p_period_start timestamptz,
  p_period_end timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing uuid;
  v_batch    uuid;
  v_currency char(3);
  v_group    record;
  v_payout   uuid;
  v_provider uuid;
  v_method   uuid;
begin
  if not (private.is_service_context() or public.has_permission('process_payouts')) then
    raise exception 'process_payouts permission required' using errcode = '42501';
  end if;
  if p_country_id is null or p_period_start is null or p_period_end is null
     or p_period_end <= p_period_start then
    raise exception 'valid country and period are required' using errcode = '22023';
  end if;

  select pb.id into v_existing from public.payout_batches pb
   where pb.country_id = p_country_id and pb.period_start = p_period_start and pb.period_end = p_period_end;
  if v_existing is not null then
    return v_existing;
  end if;

  select cur.code into v_currency
    from public.countries c join public.currencies cur on cur.id = c.default_currency_id
   where c.id = p_country_id;
  if v_currency is null then
    raise exception 'country % has no default currency', p_country_id using errcode = 'P0002';
  end if;

  -- Unpaid, unrefunded earnings of completed jobs in the period, grouped by
  -- driver and by the fleet the job was done for (none for own jobs). Cash
  -- jobs are left out: the fare was collected in hand.
  create temporary table if not exists pg_temp.payout_lines (
    ledger_id uuid, calculated_at timestamptz, job_id uuid, driver_id uuid, fleet_id uuid,
    gross numeric, commission numeric, withholding numeric, net numeric
  ) on commit drop;
  truncate pg_temp.payout_lines;
  insert into pg_temp.payout_lines
  select cl.id, cl.calculated_at, cl.job_id, cl.driver_id, fbe.fleet_id,
         cl.driver_gross_earning, cl.commission_amount, cl.withholding_tax_amount,
         cl.driver_net_earning - cl.withholding_tax_amount
    from public.commission_ledger cl
    join public.jobs j on j.id = cl.job_id
    join public.cities c on c.id = j.city_id
    left join public.payout_items pi on pi.commission_ledger_id = cl.id
    left join public.fleet_billing_events fbe on fbe.commission_ledger_id = cl.id
   where j.status = 'completed'
     and j.completed_at >= p_period_start and j.completed_at < p_period_end
     and c.country_id = p_country_id
     and cl.is_refunded = false
     and j.payment_method is distinct from 'cash'
     and pi.id is null;

  insert into public.payout_batches (
    country_id, period_start, period_end, status, total_amount, currency_code, driver_count, initiated_by
  )
  select p_country_id, p_period_start, p_period_end, 'draft', coalesce(sum(g.net), 0), v_currency, count(*), auth.uid()
    from (select driver_id, fleet_id, sum(net) net from pg_temp.payout_lines
           group by driver_id, fleet_id having sum(net) > 0) g
  returning id into v_batch;

  for v_group in
    select driver_id, fleet_id, sum(gross) gross, sum(commission) commission,
           sum(withholding) withholding, sum(net) net
      from pg_temp.payout_lines
     group by driver_id, fleet_id
    having sum(net) > 0
  loop
    v_provider := null;
    v_method := null;
    if v_group.fleet_id is not null then
      select f.payout_provider_id into v_provider from public.fleets f where f.id = v_group.fleet_id;
      if v_provider is null then
        select pp.id into v_provider from public.payment_providers pp
         where pp.country_id = p_country_id and pp.is_active and pp.supports_payouts
         order by pp.is_default desc, pp.created_at limit 1;
      end if;
    else
      select pm.provider_id, pm.id into v_provider, v_method
        from public.payment_methods pm
        join public.payment_providers pp on pp.id = pm.provider_id
       where pm.profile_id = v_group.driver_id and pm.is_active and pp.is_active and pp.supports_payouts
       order by pm.is_default desc, pm.last_used_at desc nulls last, pm.created_at
       limit 1;
      if v_provider is null then
        -- No saved method: pay to the driver's phone through the default gateway.
        select pp.id into v_provider from public.payment_providers pp
         where pp.country_id = p_country_id and pp.is_active and pp.supports_payouts
         order by pp.is_default desc, pp.created_at limit 1;
      end if;
    end if;

    insert into public.payouts (
      batch_id, driver_id, fleet_id, period_start, period_end, amount, currency_code,
      gross_earnings, commission_deducted, withholding_tax, net_amount,
      payment_provider_id, payment_method_id, status
    ) values (
      v_batch, v_group.driver_id, v_group.fleet_id, p_period_start, p_period_end,
      round(v_group.net, 2), v_currency, round(v_group.gross, 2), round(v_group.commission, 2),
      round(v_group.withholding, 2), round(v_group.net, 2), v_provider, v_method, 'pending'
    )
    returning id into v_payout;

    insert into public.payout_items (payout_id, commission_ledger_id, commission_calculated_at, job_id, amount)
    select v_payout, l.ledger_id, l.calculated_at, l.job_id, round(l.net, 2)
      from pg_temp.payout_lines l
     where l.driver_id = v_group.driver_id
       and l.fleet_id is not distinct from v_group.fleet_id
       and l.net > 0;
  end loop;

  return v_batch;
end;
$$;

comment on function public.create_payout_batch(uuid, timestamptz, timestamptz) is
  'Aggregates completed, unrefunded, unpaid, non-cash commission-ledger entries into one batch: one payout per driver for their own jobs and one per driver and fleet for fleet jobs (paid to the fleet), with per-job payout items.';

revoke all on function public.create_payout_batch(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.create_payout_batch(uuid, timestamptz, timestamptz) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Switching providers from the console
-- ----------------------------------------------------------------------------
-- Turn a provider on or off and/or make it the country's default, in one
-- step (the default moves atomically, so the one-default index never trips).
create or replace function public.admin_set_payment_provider(
  p_provider_id uuid,
  p_is_active boolean default null,
  p_make_default boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_provider public.payment_providers;
begin
  if not public.has_permission('manage_payments') then
    raise exception 'manage_payments permission required' using errcode = '42501';
  end if;

  select * into v_provider from public.payment_providers where id = p_provider_id for update;
  if not found then
    raise exception 'payment provider not found' using errcode = 'P0002';
  end if;

  if p_make_default and p_is_active is false then
    raise exception 'an inactive provider cannot be the default' using errcode = '22023';
  end if;
  if p_is_active is false and v_provider.is_default then
    raise exception 'make another provider the default before turning this one off' using errcode = '23514';
  end if;

  if p_is_active is not null then
    update public.payment_providers set is_active = p_is_active where id = p_provider_id;
  end if;

  if p_make_default then
    update public.payment_providers set is_default = false
     where country_id = v_provider.country_id and is_default and id <> p_provider_id;
    update public.payment_providers set is_default = true, is_active = true where id = p_provider_id;
  end if;
end;
$$;

comment on function public.admin_set_payment_provider(uuid, boolean, boolean) is
  'Console: activate/deactivate a payment provider and/or make it the country default (manage_payments).';

revoke all on function public.admin_set_payment_provider(uuid, boolean, boolean) from public, anon;
grant execute on function public.admin_set_payment_provider(uuid, boolean, boolean) to authenticated;
