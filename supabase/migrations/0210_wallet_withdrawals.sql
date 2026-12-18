-- Driver wallet withdrawals (cash-out) to mobile money.
--
-- Deposits already exist (wallet_topups). This adds the other direction:
-- a driver, or a fleet owner for the fleet wallet, withdraws from the wallet
-- to a mobile-money number through the country's payout gateway.
--
-- Money safety:
-- * The amount is debited (held) the moment the request is created, under
--   the wallet row lock, so it cannot be spent or withdrawn twice.
-- * Only one withdrawal may be in flight per wallet.
-- * If the gateway rejects or later fails the transfer, the hold is returned
--   to the wallet exactly once.
-- * The wallet is now the single source of truth for what a driver is owed,
--   so create_payout_batch pays at most what is still in the wallet; earnings
--   a driver already withdrew are never paid again by a staff batch.

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------
create table if not exists public.wallet_withdrawals (
  id                 uuid primary key default gen_random_uuid(),
  profile_id         uuid not null references public.profiles (id) on delete restrict,
  fleet_id           uuid references public.fleets (id) on delete restrict,
  provider_id        uuid not null references public.payment_providers (id) on delete restrict,
  amount             numeric(14,2) not null,
  currency_code      char(3) not null references public.currencies (code) on update cascade on delete restrict,
  phone              text not null,
  recipient_name     text,
  order_reference    text not null,
  provider_reference text,
  status             text not null default 'pending',
  failure_reason     text,
  idempotency_key    text not null,
  created_by         uuid not null references public.profiles (id) on delete restrict,
  sent_at            timestamptz,
  completed_at       timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),

  constraint wallet_withdrawals_amount_check check (amount > 0),
  constraint wallet_withdrawals_status_check
    check (status in ('pending', 'processing', 'succeeded', 'failed', 'cancelled')),
  constraint wallet_withdrawals_order_reference_check check (order_reference ~ '^[A-Z0-9]{6,20}$'),
  constraint wallet_withdrawals_order_reference_key unique (order_reference),
  constraint wallet_withdrawals_idempotency_key unique (created_by, idempotency_key),
  constraint wallet_withdrawals_completed_check
    check (status in ('pending', 'processing') or completed_at is not null)
);

create unique index if not exists wallet_withdrawals_provider_reference_key
  on public.wallet_withdrawals (provider_id, provider_reference) where provider_reference is not null;
create index if not exists wallet_withdrawals_profile_idx
  on public.wallet_withdrawals (profile_id, created_at desc);
create index if not exists wallet_withdrawals_open_idx
  on public.wallet_withdrawals (status, created_at) where status in ('pending', 'processing');
-- At most one withdrawal in flight per wallet (profile + currency).
create unique index if not exists wallet_withdrawals_one_open_per_wallet
  on public.wallet_withdrawals (profile_id, currency_code) where status in ('pending', 'processing');

comment on table public.wallet_withdrawals is
  'Money a driver or fleet owner takes out of their wallet to mobile money. The wallet is debited when the request is created and credited back if the transfer fails.';
comment on column public.wallet_withdrawals.profile_id is
  'The wallet debited: the driver, or the fleet owner when fleet_id is set.';
comment on column public.wallet_withdrawals.status is
  'pending: held, not yet sent; processing: accepted by the gateway; succeeded: money delivered; failed/cancelled: money returned to the wallet.';

create trigger trg_wallet_withdrawals_updated_at
  before update on public.wallet_withdrawals
  for each row execute function public.set_updated_at();

alter table public.wallet_withdrawals enable row level security;

create policy wallet_withdrawals_select_own_or_staff
  on public.wallet_withdrawals for select to authenticated
  using (
    profile_id = (select auth.uid())
    or created_by = (select auth.uid())
    or (select public.has_permission('view_all_wallets'))
  );

revoke all on public.wallet_withdrawals from anon;
revoke insert, update, delete on public.wallet_withdrawals from authenticated;
grant select on public.wallet_withdrawals to authenticated;
grant all on public.wallet_withdrawals to service_role;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function private.resolve_payout_provider(p_country_id uuid, p_code text default null)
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
     where country_id = p_country_id and code = btrim(p_code) and is_active and supports_payouts;
    if not found then
      raise exception 'payout provider % is not active in this country', p_code using errcode = 'P0002';
    end if;
    return v_provider;
  end if;

  select * into v_provider from public.payment_providers
   where country_id = p_country_id and is_active and supports_payouts
   order by is_default desc, created_at
   limit 1;
  if not found then
    raise exception 'no active payout provider in this country' using errcode = 'P0002';
  end if;
  return v_provider;
end;
$$;

revoke all on function private.resolve_payout_provider(uuid, text) from public, anon, authenticated;

-- What can be withdrawn now: the wallet balance less staff payouts already
-- queued against it (they will debit the wallet when executed).
create or replace function private.wallet_withdrawable(p_profile_id uuid, p_currency_code char(3))
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(
    coalesce((select w.cached_balance from public.wallets w
               where w.profile_id = p_profile_id and w.currency_code = p_currency_code), 0)
    - coalesce((select sum(p.net_amount) from public.payouts p
                 where p.driver_id = p_profile_id and p.currency_code = p_currency_code
                   and p.status in ('pending', 'on_hold', 'processing')), 0),
    0
  )::numeric(14,2);
$$;

revoke all on function private.wallet_withdrawable(uuid, char) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Create: validates, holds the money, records the request
-- ---------------------------------------------------------------------------
create or replace function public.wallet_withdrawal_create(
  p_amount numeric,
  p_phone text,
  p_idempotency_key text,
  p_provider_code text default null,
  p_fleet_id uuid default null
)
returns table (
  withdrawal_id uuid,
  order_reference text,
  provider_code text,
  currency_code char(3),
  amount numeric,
  status text
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid       uuid := auth.uid();
  v_profile   uuid;
  v_country   uuid;
  v_fleet     public.fleets;
  v_driver    public.drivers;
  v_provider  public.payment_providers;
  v_currency  char(3);
  v_existing  public.wallet_withdrawals;
  v_available numeric(14,2);
  v_name      text;
  v_id        uuid := gen_random_uuid();
  v_ref       text;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency key is required' using errcode = '22023';
  end if;

  -- A retried request returns the same withdrawal; nothing is held twice.
  select * into v_existing from public.wallet_withdrawals w
   where w.created_by = v_uid and w.idempotency_key = btrim(p_idempotency_key);
  if found then
    return query
      select v_existing.id, v_existing.order_reference,
             (select pp.code from public.payment_providers pp where pp.id = v_existing.provider_id),
             v_existing.currency_code, v_existing.amount, v_existing.status;
    return;
  end if;

  if p_amount is null or p_amount < 1000 or p_amount > 5000000 then
    raise exception 'withdrawal amount must be between 1,000 and 5,000,000' using errcode = '22023';
  end if;
  if p_amount <> round(p_amount) then
    raise exception 'withdrawal amount must be a whole number' using errcode = '22023';
  end if;
  if p_phone is null or p_phone !~ '^\+?[0-9]{9,15}$' then
    raise exception 'a valid mobile money number is required' using errcode = '22023';
  end if;

  if p_fleet_id is not null then
    v_fleet := private.fleet_require(p_fleet_id, 'view_fleet_earnings');
    -- Only the owner may move the fleet's money out.
    if v_fleet.owner_profile_id is distinct from v_uid then
      raise exception 'only the fleet owner can withdraw from the fleet wallet' using errcode = '42501';
    end if;
    v_profile := v_fleet.owner_profile_id;
    v_country := v_fleet.country_id;
  else
    select * into v_driver from public.drivers d where d.id = v_uid;
    if not found then
      raise exception 'only drivers and fleet owners can withdraw from a wallet' using errcode = '42501';
    end if;
    -- A fleet driver's trip earnings belong to the fleet and are paid to it;
    -- the fleet owner withdraws from the fleet wallet instead.
    if exists (select 1 from public.fleet_members fm where fm.driver_id = v_driver.id and fm.is_active) then
      raise exception 'you drive for a fleet: your fleet owner withdraws your earnings' using errcode = '42501';
    end if;
    if v_driver.verification_status = 'suspended' then
      raise exception 'withdrawals are paused while your account is suspended; contact support'
        using errcode = '42501';
    end if;
    v_profile := v_driver.id;
    v_country := v_driver.country_id;
  end if;

  v_provider := private.resolve_payout_provider(v_country, p_provider_code);

  select cur.code into v_currency
    from public.countries c join public.currencies cur on cur.id = c.default_currency_id
   where c.id = v_country;
  if v_currency is null then
    raise exception 'country has no default currency' using errcode = 'P0002';
  end if;

  -- Serialise on the wallet row so the balance check and the hold are atomic.
  insert into public.wallets (profile_id, currency_code)
  values (v_profile, v_currency)
  on conflict (profile_id, currency_code) do nothing;
  perform 1 from public.wallets w
   where w.profile_id = v_profile and w.currency_code = v_currency
   for update;

  if exists (
    select 1 from public.wallet_withdrawals w
     where w.profile_id = v_profile and w.currency_code = v_currency
       and w.status in ('pending', 'processing')
  ) then
    raise exception 'a withdrawal is already in progress; wait for it to finish' using errcode = '23514';
  end if;

  v_available := private.wallet_withdrawable(v_profile, v_currency);
  if p_amount > v_available then
    raise exception 'insufficient balance: you can withdraw up to % %', v_available, v_currency
      using errcode = '23514';
  end if;

  select nullif(btrim(p.full_name), '') into v_name from public.profiles p where p.id = v_profile;
  v_ref := 'WD' || upper(substr(replace(v_id::text, '-', ''), 1, 18));

  insert into public.wallet_withdrawals (
    id, profile_id, fleet_id, provider_id, amount, currency_code, phone, recipient_name,
    order_reference, status, idempotency_key, created_by
  ) values (
    v_id, v_profile, p_fleet_id, v_provider.id, p_amount, v_currency, p_phone, v_name,
    v_ref, 'pending', btrim(p_idempotency_key), v_uid
  );

  -- Hold the money now. wallet_post refuses a frozen wallet.
  perform private.wallet_post(
    v_profile, -p_amount, v_currency,
    'payout', 'wallet_withdrawal', v_id,
    case when p_fleet_id is not null then 'Fleet wallet withdrawal' else 'Withdrawal to mobile money' end,
    true, false
  );

  return query select v_id, v_ref, v_provider.code, v_currency, p_amount, 'pending'::text;
end;
$$;

comment on function public.wallet_withdrawal_create(numeric, text, text, text, uuid) is
  'Creates a withdrawal for the calling driver (or the fleet wallet, for its owner), holding the amount from the wallet at once. The wallet-withdraw-initiate Edge Function then sends it through the payout gateway.';

revoke all on function public.wallet_withdrawal_create(numeric, text, text, text, uuid) from public, anon;
grant execute on function public.wallet_withdrawal_create(numeric, text, text, text, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Sent: the gateway accepted the transfer
-- ---------------------------------------------------------------------------
create or replace function public.wallet_withdrawal_mark_sent(
  p_withdrawal_id uuid,
  p_provider_reference text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.wallet_withdrawals;
begin
  if not private.is_service_context() then
    raise exception 'service role required' using errcode = '42501';
  end if;

  update public.wallet_withdrawals
     set status = 'processing',
         provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
         sent_at = coalesce(sent_at, now())
   where id = p_withdrawal_id and status = 'pending'
  returning * into v_row;

  if not found then
    select * into v_row from public.wallet_withdrawals where id = p_withdrawal_id;
    if not found then
      raise exception 'withdrawal % not found', p_withdrawal_id using errcode = 'P0002';
    end if;
  end if;
  return v_row.status;
end;
$$;

revoke all on function public.wallet_withdrawal_mark_sent(uuid, text) from public, anon, authenticated;
grant execute on function public.wallet_withdrawal_mark_sent(uuid, text) to service_role;

-- ---------------------------------------------------------------------------
-- Complete: terminal status; a failed transfer returns the money once
-- ---------------------------------------------------------------------------
create or replace function public.wallet_withdrawal_complete(
  p_withdrawal_id uuid,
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
  v_row public.wallet_withdrawals;
begin
  if not (private.is_service_context() or public.has_permission('manage_payments')) then
    raise exception 'manage_payments permission required' using errcode = '42501';
  end if;
  if p_status not in ('succeeded', 'failed', 'cancelled') then
    raise exception 'unsupported terminal status %', p_status using errcode = '22023';
  end if;

  select * into v_row from public.wallet_withdrawals where id = p_withdrawal_id for update;
  if not found then
    raise exception 'withdrawal % not found', p_withdrawal_id using errcode = 'P0002';
  end if;
  if v_row.status not in ('pending', 'processing') then
    return v_row.status;
  end if;

  update public.wallet_withdrawals
     set status = p_status,
         provider_reference = coalesce(nullif(btrim(p_provider_reference), ''), provider_reference),
         failure_reason = case when p_status = 'succeeded' then null
                               else coalesce(nullif(btrim(p_failure_reason), ''), 'provider reported ' || p_status) end,
         completed_at = now()
   where id = p_withdrawal_id;

  if p_status in ('failed', 'cancelled') then
    perform private.wallet_post(
      v_row.profile_id, v_row.amount, v_row.currency_code,
      'adjustment', 'wallet_withdrawal', v_row.id,
      'Withdrawal returned: transfer did not go through',
      false, false
    );
  end if;

  insert into private.audit_log (actor_id, action, entity_type, entity_id, old_value, new_value, created_at)
  values (
    auth.uid(), 'payout_changed', 'wallet_withdrawal', v_row.id,
    jsonb_build_object('status', v_row.status, 'amount', v_row.amount),
    jsonb_build_object('status', p_status, 'reason', p_failure_reason),
    now()
  );

  return p_status;
end;
$$;

comment on function public.wallet_withdrawal_complete(uuid, text, text, text) is
  'Moves an open withdrawal to its terminal status once. failed/cancelled returns the held amount to the wallet.';

revoke all on function public.wallet_withdrawal_complete(uuid, text, text, text) from public, anon;
grant execute on function public.wallet_withdrawal_complete(uuid, text, text, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Wallet summary: adds what can be withdrawn now
-- ---------------------------------------------------------------------------
drop function if exists public.my_wallet_summary(uuid);

create function public.my_wallet_summary(p_fleet_id uuid default null)
returns table (
  profile_id uuid,
  currency_code char(3),
  balance numeric,
  is_frozen boolean,
  withdrawable numeric,
  withdrawal_in_progress boolean,
  can_withdraw boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_profile  uuid := auth.uid();
  v_fleet    public.fleets;
  v_currency char(3);
  v_can      boolean;
begin
  if v_profile is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_fleet_id is not null then
    v_fleet := private.fleet_require(p_fleet_id, 'view_fleet_earnings', true);
    v_can := v_fleet.owner_profile_id = v_profile;
    v_profile := v_fleet.owner_profile_id;
    select cur.code into v_currency from public.countries c
      join public.currencies cur on cur.id = c.default_currency_id where c.id = v_fleet.country_id;
  else
    select cur.code into v_currency from public.drivers d
      join public.countries c on c.id = d.country_id
      join public.currencies cur on cur.id = c.default_currency_id
     where d.id = v_profile;
    v_can := found
      and not exists (select 1 from public.fleet_members fm where fm.driver_id = v_profile and fm.is_active)
      and not exists (select 1 from public.drivers d where d.id = v_profile and d.verification_status = 'suspended');
  end if;

  return query
    select v_profile,
           coalesce(w.currency_code, v_currency),
           coalesce(w.cached_balance, 0),
           coalesce(w.is_frozen, false),
           case when coalesce(w.is_frozen, false) or not coalesce(v_can, false) then 0::numeric
                else private.wallet_withdrawable(v_profile, coalesce(w.currency_code, v_currency)) end,
           exists (
             select 1 from public.wallet_withdrawals ww
              where ww.profile_id = v_profile
                and ww.currency_code = coalesce(w.currency_code, v_currency)
                and ww.status in ('pending', 'processing')
           ),
           coalesce(v_can, false) and not coalesce(w.is_frozen, false)
      from (select 1) one
      left join public.wallets w on w.profile_id = v_profile and w.currency_code = v_currency;
end;
$$;

revoke all on function public.my_wallet_summary(uuid) from public, anon;
grant execute on function public.my_wallet_summary(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Staff payout batches: never pay more than is still in the wallet
-- ---------------------------------------------------------------------------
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
  v_balance  numeric(14,2);
  v_reserved numeric(14,2);
  v_net      numeric(14,2);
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
    -- The wallet is the single source of truth for what a driver is owed:
    -- earnings are credited to it and drivers can withdraw from it
    -- themselves. Pay at most what is still in the wallet (less payouts
    -- already queued), so earnings that were withdrawn are never paid twice.
    -- Lines left unpaid stay unlinked and are reconsidered next batch.
    select coalesce(w.cached_balance, 0) into v_balance
      from public.wallets w
     where w.profile_id = v_group.driver_id and w.currency_code = v_currency;
    select coalesce(sum(p.net_amount), 0) into v_reserved
      from public.payouts p
     where p.driver_id = v_group.driver_id
       and p.currency_code = v_currency
       and p.status in ('pending', 'on_hold', 'processing');
    v_net := least(round(v_group.net, 2), coalesce(v_balance, 0) - v_reserved);
    if v_net is null or v_net <= 0 then
      continue;
    end if;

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
      v_net, v_currency, round(v_group.gross, 2), round(v_group.commission, 2),
      round(v_group.withholding, 2), v_net, v_provider, v_method, 'pending'
    )
    returning id into v_payout;

    insert into public.payout_items (payout_id, commission_ledger_id, commission_calculated_at, job_id, amount)
    select v_payout, l.ledger_id, l.calculated_at, l.job_id, round(l.net, 2)
      from pg_temp.payout_lines l
     where l.driver_id = v_group.driver_id
       and l.fleet_id is not distinct from v_group.fleet_id
       and l.net > 0;
  end loop;

  -- Totals reflect what will actually be paid after the wallet cap.
  update public.payout_batches pb
     set total_amount = coalesce((select sum(p.net_amount) from public.payouts p where p.batch_id = pb.id), 0),
         driver_count = (select count(*) from public.payouts p where p.batch_id = pb.id)
   where pb.id = v_batch;

  return v_batch;
end;
$$;

comment on function public.create_payout_batch(uuid, timestamptz, timestamptz) is
  'Aggregates completed, unrefunded, unpaid, non-cash commission-ledger entries into one batch: one payout per driver for their own jobs and one per driver and fleet for fleet jobs (paid to the fleet), with per-job payout items.';

revoke all on function public.create_payout_batch(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.create_payout_batch(uuid, timestamptz, timestamptz) to authenticated, service_role;
