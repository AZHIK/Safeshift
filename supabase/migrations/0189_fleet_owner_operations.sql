-- ============================================================================
-- SafeShift — Migration 0189
-- Fleet owners run their fleet in the admin console.
--
-- 1. Permissions: the fleet_owner role can view its fleet, manage drivers,
--    vehicles and the fleet's details, and see earnings.
-- 2. Fleet payouts: the driver's share of a fleet job is paid to the fleet
--    (decision 2026-11-30): fleets get a payout phone and provider, payouts
--    record the fleet they pay, and a batch makes one payout per driver per
--    fleet, sent to the fleet's account.
-- 3. Fleet jobs are recorded when commission is charged: every commission
--    ledger row of a fleet driver gets its fleet_billing_events row (the
--    commission SafeShift charged on the fleet's job). Until now this table
--    was only filled by seed data.
-- 4. Owner operations, as permission-checked functions: list and remove
--    drivers, add, retire and assign vehicles, add documents and submit
--    them for verification, see jobs, earnings and statements, and edit the
--    fleet's details. Staff with manage_fleets may use them for any fleet in
--    their territory (to help an owner).
-- 5. Storage: owners may upload documents for their own drivers and vehicles.
--
-- Driver accounts are created by the fleet-driver-create Edge Function
-- (it needs the service role); it adds the membership through
-- private.fleet_attach_driver below.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Permissions
-- ----------------------------------------------------------------------------
insert into public.admin_permissions_catalog (permission_key, description, category) values
  ('view_fleet', 'View the fleet you own', 'operations'),
  ('manage_fleet_vehicles', 'Add, retire and assign your fleet''s vehicles', 'operations'),
  ('manage_fleet_drivers', 'Invite and remove fleet drivers', 'operations'),
  ('view_fleet_earnings', 'View your fleet''s earnings and payouts', 'finance'),
  ('manage_fleet_profile', 'Edit your fleet''s details and payout account', 'operations')
on conflict (permission_key) do nothing;

insert into public.admin_role_permissions (role_name, permission_key) values
  ('fleet_owner', 'view_fleet'),
  ('fleet_owner', 'manage_fleet_vehicles'),
  ('fleet_owner', 'manage_fleet_drivers'),
  ('fleet_owner', 'view_fleet_earnings'),
  ('fleet_owner', 'manage_fleet_profile')
on conflict (role_name, permission_key) do nothing;

-- ----------------------------------------------------------------------------
-- 2. Fleet payout account, and payouts that pay a fleet
-- ----------------------------------------------------------------------------
alter table public.fleets
  add column if not exists payout_phone text,
  add column if not exists payout_provider_id uuid references public.payment_providers (id) on delete set null;

alter table public.fleets drop constraint if exists fleets_payout_phone_check;
alter table public.fleets add constraint fleets_payout_phone_check
  check (payout_phone is null or payout_phone ~ '^\+[1-9][0-9]{7,14}$');

comment on column public.fleets.payout_phone is
  'Mobile-money number the fleet''s payouts are sent to (international format). Set by the owner.';

alter table public.payouts
  add column if not exists fleet_id uuid references public.fleets (id) on delete restrict;

comment on column public.payouts.fleet_id is
  'Set when the payout pays a fleet: the driver''s earnings on that fleet''s jobs, sent to the fleet''s payout account.';

-- One payout per driver, per fleet (or none), per period.
alter table public.payouts drop constraint if exists payouts_driver_period_key;
create unique index if not exists payouts_driver_fleet_period_key
  on public.payouts (driver_id, coalesce(fleet_id, '00000000-0000-0000-0000-000000000000'::uuid), period_start, period_end);
create index if not exists payouts_fleet_idx on public.payouts (fleet_id, period_start desc) where fleet_id is not null;

-- ----------------------------------------------------------------------------
-- 3. Fleet jobs recorded when commission is charged
-- ----------------------------------------------------------------------------

-- The fleet a driver works for right now (as the commission calculation
-- decides it): the driver's current fleet, else their newest active membership.
create or replace function private.driver_fleet(p_driver_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select d.current_fleet_id from public.drivers d where d.id = p_driver_id),
    (select fm.fleet_id from public.fleet_members fm
      where fm.driver_id = p_driver_id and fm.is_active
      order by fm.joined_at desc limit 1)
  );
$$;

revoke all on function private.driver_fleet(uuid) from public, anon, authenticated;

create or replace function private.record_fleet_billing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fleet uuid := private.driver_fleet(new.driver_id);
begin
  if v_fleet is null then
    return new;
  end if;
  insert into public.fleet_billing_events (
    fleet_id, job_id, commission_ledger_id, commission_calculated_at,
    fleet_commission_rate, fleet_commission_amount, currency_code, accrued_at
  ) values (
    v_fleet, new.job_id, new.id, new.calculated_at,
    round(least(greatest(coalesce(new.commission_rate * 100,
      case when new.driver_gross_earning > 0 then new.commission_amount / new.driver_gross_earning * 100 else 0 end), 0), 100), 2),
    new.commission_amount, new.currency_code, new.calculated_at
  )
  on conflict (commission_ledger_id) do nothing;
  return new;
end;
$$;

revoke all on function private.record_fleet_billing() from public, anon, authenticated;

drop trigger if exists trg_commission_ledger_fleet_billing on public.commission_ledger;
create trigger trg_commission_ledger_fleet_billing
  after insert on public.commission_ledger
  for each row execute function private.record_fleet_billing();

-- Earlier fleet jobs not yet paid out: attribute them to the driver's fleet.
insert into public.fleet_billing_events (
  fleet_id, job_id, commission_ledger_id, commission_calculated_at,
  fleet_commission_rate, fleet_commission_amount, currency_code, accrued_at
)
select private.driver_fleet(cl.driver_id), cl.job_id, cl.id, cl.calculated_at,
       round(least(greatest(coalesce(cl.commission_rate * 100,
         case when cl.driver_gross_earning > 0 then cl.commission_amount / cl.driver_gross_earning * 100 else 0 end), 0), 100), 2),
       cl.commission_amount, cl.currency_code, cl.calculated_at
from public.commission_ledger cl
where private.driver_fleet(cl.driver_id) is not null
  and not exists (select 1 from public.fleet_billing_events f where f.commission_ledger_id = cl.id)
  and not exists (select 1 from public.payout_items pi where pi.commission_ledger_id = cl.id)
on conflict (commission_ledger_id) do nothing;

-- ----------------------------------------------------------------------------
-- 4. Payout batches: fleet jobs are paid to the fleet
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
  -- driver and by the fleet the job was done for (none for own jobs).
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
      -- Paid to the fleet's payout account (the owner's phone if none is set).
      select f.payout_provider_id into v_provider from public.fleets f where f.id = v_group.fleet_id;
      if v_provider is null then
        select pp.id into v_provider from public.payment_providers pp
         where pp.country_id = p_country_id and pp.is_active and pp.supports_payouts
         order by pp.created_at limit 1;
      end if;
    else
      select pm.provider_id, pm.id into v_provider, v_method
        from public.payment_methods pm
        join public.payment_providers pp on pp.id = pm.provider_id
       where pm.profile_id = v_group.driver_id and pm.is_active and pp.is_active and pp.supports_payouts
       order by pm.is_default desc, pm.last_used_at desc nulls last, pm.created_at
       limit 1;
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
  'Aggregates completed, unrefunded, unpaid commission-ledger entries into one batch: one payout per driver for their own jobs and one per driver and fleet for fleet jobs (paid to the fleet), with per-job payout items.';

revoke all on function public.create_payout_batch(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.create_payout_batch(uuid, timestamptz, timestamptz) to authenticated, service_role;

-- Where a payout is sent: the fleet's payout phone (else its owner's phone)
-- for a fleet payout, the driver's phone otherwise. Used by payout-execute.
create or replace function public.payout_destination_phone(p_payout_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p.fleet_id is not null then coalesce(
      f.payout_phone,
      (select pr.phone from public.profiles pr where pr.id = f.owner_profile_id))
    else (select pr.phone from public.profiles pr where pr.id = p.driver_id)
  end
  from public.payouts p
  left join public.fleets f on f.id = p.fleet_id
  where p.id = p_payout_id;
$$;

revoke all on function public.payout_destination_phone(uuid) from public, anon, authenticated;
grant execute on function public.payout_destination_phone(uuid) to service_role;

-- ----------------------------------------------------------------------------
-- 5. Access helpers
-- ----------------------------------------------------------------------------

-- May the caller act on this fleet? Its owner with the owner permission, or
-- staff whose manage_fleets (or, for reading, view_all_fleets) covers it.
create or replace function private.fleet_can(p_fleet uuid, p_owner_permission text, p_read_only boolean default false)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.fleets f
     where f.id = p_fleet
       and (
         (public.is_fleet_owner(f.id) and public.has_permission(p_owner_permission))
         or coalesce(private.staff_scope('manage_fleets', f.country_id, f.primary_city_id), false)
         or (p_read_only and coalesce(private.staff_scope('view_all_fleets', f.country_id, f.primary_city_id), false))
       )
  );
$$;

revoke all on function private.fleet_can(uuid, text, boolean) from public, anon, authenticated;

create or replace function private.fleet_require(p_fleet uuid, p_owner_permission text, p_read_only boolean default false)
returns public.fleets
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not private.fleet_can(p_fleet, p_owner_permission, p_read_only) then
    raise exception 'You do not have access to this fleet' using errcode = '42501';
  end if;
  select * into v_fleet from public.fleets where id = p_fleet;
  return v_fleet;
end;
$$;

revoke all on function private.fleet_require(uuid, text, boolean) from public, anon, authenticated;

-- An active driver of the fleet.
create or replace function private.fleet_has_driver(p_fleet uuid, p_driver uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.fleet_members fm
                  where fm.fleet_id = p_fleet and fm.driver_id = p_driver and fm.is_active);
$$;

-- A vehicle the fleet operates (owned, or added to it).
create or replace function private.fleet_has_vehicle(p_fleet uuid, p_vehicle uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.fleet_vehicles fv
                  where fv.fleet_id = p_fleet and fv.vehicle_id = p_vehicle and fv.is_active)
      or exists (select 1 from public.vehicles v where v.id = p_vehicle and v.owner_fleet_id = p_fleet);
$$;

revoke all on function private.fleet_has_driver(uuid, uuid) from public, anon, authenticated;
revoke all on function private.fleet_has_vehicle(uuid, uuid) from public, anon, authenticated;

-- Used by storage policies (so in public, callable by signed-in users): the
-- caller owns a fleet this driver/vehicle folder belongs to.
create or replace function public.owns_fleet_driver_folder(p_driver text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.fleet_members fm
     where fm.driver_id::text = p_driver and fm.is_active and public.is_fleet_owner(fm.fleet_id)
       and public.has_permission('manage_fleet_drivers'));
$$;

create or replace function public.owns_fleet_vehicle_folder(p_vehicle text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.vehicles v
     where v.id::text = p_vehicle
       and (
         (v.owner_fleet_id is not null and public.is_fleet_owner(v.owner_fleet_id))
         or exists (select 1 from public.fleet_vehicles fv
                     where fv.vehicle_id = v.id and fv.is_active and public.is_fleet_owner(fv.fleet_id))
       )
       and public.has_permission('manage_fleet_vehicles'));
$$;

revoke all on function public.owns_fleet_driver_folder(text) from public, anon;
revoke all on function public.owns_fleet_vehicle_folder(text) from public, anon;
grant execute on function public.owns_fleet_driver_folder(text) to authenticated;
grant execute on function public.owns_fleet_vehicle_folder(text) to authenticated;

-- Membership for a driver account the fleet-driver-create function made.
create or replace function private.fleet_attach_driver(p_fleet uuid, p_driver uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.fleet_members where driver_id = p_driver and is_active and fleet_id <> p_fleet) then
    raise exception 'This driver already belongs to another fleet' using errcode = '23505';
  end if;
  insert into public.fleet_members (fleet_id, driver_id, role)
  select p_fleet, p_driver, 'driver'
   where not exists (select 1 from public.fleet_members where fleet_id = p_fleet and driver_id = p_driver and is_active);
  update public.drivers set current_fleet_id = p_fleet where id = p_driver;
end;
$$;

revoke all on function private.fleet_attach_driver(uuid, uuid) from public, anon, authenticated;
grant execute on function private.fleet_attach_driver(uuid, uuid) to service_role;

-- ----------------------------------------------------------------------------
-- 6. Owner operations
-- ----------------------------------------------------------------------------

-- The fleets the caller owns (an owner usually has one).
create or replace function public.fleet_my_fleets()
returns table (id uuid, name text, registration_number text, is_active boolean, verified_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.name, f.registration_number, f.is_active, f.verified_at
    from public.fleets f
   where public.is_fleet_owner(f.id) and public.has_permission('view_fleet')
   order by f.created_at;
$$;

-- Headline numbers for the fleet's home page.
create or replace function public.fleet_overview(p_fleet uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets := private.fleet_require(p_fleet, 'view_fleet', true);
  v_month_start timestamptz := date_trunc('month', now() at time zone 'Africa/Dar_es_Salaam') at time zone 'Africa/Dar_es_Salaam';
  v_earnings boolean := private.fleet_can(p_fleet, 'view_fleet_earnings', true);
begin
  return jsonb_build_object(
    'fleet', jsonb_build_object(
      'id', v_fleet.id, 'name', v_fleet.name, 'trading_name', v_fleet.trading_name,
      'registration_number', v_fleet.registration_number, 'is_active', v_fleet.is_active,
      'verified_at', v_fleet.verified_at, 'commission_rate_override', v_fleet.commission_rate_override,
      'payout_phone_set', v_fleet.payout_phone is not null,
      'city', (select c.name from public.cities c where c.id = v_fleet.primary_city_id),
      'country', (select c.name from public.countries c where c.id = v_fleet.country_id)),
    'drivers', (select jsonb_build_object(
        'total', count(*),
        'verified', count(*) filter (where d.verification_status = 'verified'),
        'online', count(*) filter (where d.is_available),
        'without_vehicle', count(*) filter (where not exists (
          select 1 from public.vehicle_assignments va where va.driver_id = d.id and va.is_active)))
      from public.fleet_members fm join public.drivers d on d.id = fm.driver_id
      where fm.fleet_id = p_fleet and fm.is_active),
    'vehicles', (select jsonb_build_object(
        'total', count(*),
        'verified', count(*) filter (where v.verification_status = 'verified'),
        'pending', count(*) filter (where v.verification_status = 'pending'),
        'unassigned', count(*) filter (where not exists (
          select 1 from public.vehicle_assignments va where va.vehicle_id = v.id and va.is_active)))
      from public.vehicles v
      where v.is_active and private.fleet_has_vehicle(p_fleet, v.id)),
    'active_jobs', (select count(*) from public.jobs j
      join public.fleet_members fm on fm.driver_id = j.driver_id and fm.fleet_id = p_fleet and fm.is_active
      where j.status not in ('completed', 'cancelled', 'requested', 'quoted')),
    'month', case when v_earnings then (select jsonb_build_object(
        'jobs', count(*), 'gross', coalesce(sum(cl.driver_gross_earning), 0),
        'commission', coalesce(sum(cl.commission_amount), 0),
        'net', coalesce(sum(cl.driver_net_earning - cl.withholding_tax_amount), 0),
        'currency', max(cl.currency_code))
      from public.fleet_billing_events fbe
      join public.commission_ledger cl on cl.id = fbe.commission_ledger_id and cl.calculated_at = fbe.commission_calculated_at
      where fbe.fleet_id = p_fleet and fbe.accrued_at >= v_month_start and not cl.is_refunded) end,
    'documents_pending', (select count(*) from public.verification_requests vr
      where vr.status in ('pending', 'in_review')
        and ((vr.driver_id is not null and private.fleet_has_driver(p_fleet, vr.driver_id))
          or (vr.vehicle_id is not null and private.fleet_has_vehicle(p_fleet, vr.vehicle_id))))
  );
end;
$$;

-- The fleet's drivers. Personal details are access-logged.
create or replace function public.fleet_driver_list(p_fleet uuid)
returns table (
  driver_id uuid, full_name text, phone text, email text,
  verification_status text, is_available boolean, location_updated_at timestamptz,
  vehicle_id uuid, vehicle_registration text, total_trips integer, rating numeric,
  joined_at timestamptz, active_job_id uuid, documents_pending integer, documents_rejected integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_row record;
begin
  perform private.fleet_require(p_fleet, 'view_fleet', true);
  for v_row in
    select d.id, p.full_name, p.display_name, p.phone, p.email, d.verification_status::text vs, d.is_available,
           d.location_updated_at, va.vehicle_id, v.registration_number, d.total_trips, d.rating, fm.joined_at,
           (select j.id from public.jobs j where j.driver_id = d.id
              and j.status not in ('completed', 'cancelled', 'requested', 'quoted')
            order by j.created_at desc limit 1) active_job,
           (select count(*) from public.driver_documents dd where dd.driver_id = d.id and dd.is_current
              and dd.verification_status = 'pending')::integer pend,
           (select count(*) from public.driver_documents dd where dd.driver_id = d.id and dd.is_current
              and dd.verification_status = 'rejected')::integer rej
      from public.fleet_members fm
      join public.drivers d on d.id = fm.driver_id
      join public.profiles p on p.id = d.id
      left join public.vehicle_assignments va on va.driver_id = d.id and va.is_active
      left join public.vehicles v on v.id = va.vehicle_id
     where fm.fleet_id = p_fleet and fm.is_active
     order by coalesce(p.full_name, p.display_name, p.phone)
  loop
    perform public.log_pii_select(v_row.id, 'profiles', 'phone,email,full_name');
    driver_id := v_row.id;
    full_name := coalesce(v_row.full_name, v_row.display_name);
    phone := v_row.phone;
    email := v_row.email;
    verification_status := v_row.vs;
    is_available := v_row.is_available;
    location_updated_at := v_row.location_updated_at;
    vehicle_id := v_row.vehicle_id;
    vehicle_registration := v_row.registration_number;
    total_trips := v_row.total_trips;
    rating := v_row.rating;
    joined_at := v_row.joined_at;
    active_job_id := v_row.active_job;
    documents_pending := v_row.pend;
    documents_rejected := v_row.rej;
    return next;
  end loop;
end;
$$;

-- Takes a driver out of the fleet. Their account stays; they can no longer
-- drive the fleet's vehicles, and their next jobs are their own.
create or replace function public.fleet_remove_driver(p_fleet uuid, p_driver uuid, p_reason text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_drivers');
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Give a reason of at least 3 characters' using errcode = '22023';
  end if;
  if not private.fleet_has_driver(p_fleet, p_driver) then
    raise exception 'This driver is not in your fleet' using errcode = 'P0002';
  end if;
  if private.driver_active_job_count(p_driver) > 0 then
    raise exception 'This driver is on a job. Remove them once it is finished' using errcode = '23514';
  end if;

  update public.vehicle_assignments
     set is_active = false, unassigned_at = now(), unassign_reason = 'Driver left the fleet: ' || btrim(p_reason)
   where driver_id = p_driver and is_active;
  update public.fleet_members set is_active = false, left_at = now()
   where fleet_id = p_fleet and driver_id = p_driver and is_active;
  update public.drivers
     set current_fleet_id = null, current_vehicle_id = null, is_available = false
   where id = p_driver and current_fleet_id = p_fleet;

  perform private.audit_admin_change('update', 'fleet_members', p_driver, null,
    jsonb_build_object('operation', 'remove_driver', 'fleet_id', p_fleet, 'reason', btrim(p_reason)));
end;
$$;

-- The fleet's vehicles.
create or replace function public.fleet_vehicle_list(p_fleet uuid)
returns table (
  vehicle_id uuid, registration_number text, vehicle_type text, make text, model text, year smallint,
  color text, capacity_kg numeric, capacity_m3 numeric, verification_status text, rejection_reason text,
  is_active boolean, driver_id uuid, driver_name text, documents_pending integer, documents_rejected integer,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select v.id, v.registration_number, vt.name, mk.name, md.name, v.year, v.color, v.capacity_kg, v.capacity_m3,
         v.verification_status::text, v.rejection_reason, v.is_active, va.driver_id,
         coalesce(p.full_name, p.display_name),
         (select count(*) from public.vehicle_documents vd where vd.vehicle_id = v.id and vd.is_current
            and vd.verification_status = 'pending')::integer,
         (select count(*) from public.vehicle_documents vd where vd.vehicle_id = v.id and vd.is_current
            and vd.verification_status = 'rejected')::integer,
         v.created_at
    from public.vehicles v
    join public.vehicle_types vt on vt.id = v.vehicle_type_id
    left join public.vehicle_makes mk on mk.id = v.make_id
    left join public.vehicle_models md on md.id = v.model_id
    left join public.vehicle_assignments va on va.vehicle_id = v.id and va.is_active
    left join public.profiles p on p.id = va.driver_id
   where private.fleet_can(p_fleet, 'view_fleet', true)
     and private.fleet_has_vehicle(p_fleet, v.id)
   order by v.is_active desc, v.registration_number;
$$;

-- Adds a vehicle owned by the fleet. It needs its documents and verification
-- before it can take jobs.
create or replace function public.fleet_add_vehicle(
  p_fleet uuid,
  p_vehicle_type uuid,
  p_registration text,
  p_capacity_kg numeric,
  p_make uuid default null,
  p_model uuid default null,
  p_year smallint default null,
  p_color text default null,
  p_capacity_m3 numeric default null,
  p_home_city uuid default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets := private.fleet_require(p_fleet, 'manage_fleet_vehicles');
  v_reg text := upper(regexp_replace(btrim(coalesce(p_registration, '')), '\s+', ' ', 'g'));
  v_id uuid;
begin
  if not v_fleet.is_active then
    raise exception 'This fleet is suspended' using errcode = '23514';
  end if;
  if length(v_reg) not between 2 and 20 then
    raise exception 'Enter the vehicle''s registration number' using errcode = '22023';
  end if;
  if not exists (select 1 from public.vehicle_types t where t.id = p_vehicle_type and t.is_active) then
    raise exception 'Choose an active vehicle type' using errcode = '22023';
  end if;
  if p_capacity_kg is null or p_capacity_kg <= 0 then
    raise exception 'Enter the load capacity in kilograms' using errcode = '22023';
  end if;
  if exists (select 1 from public.vehicles v where v.registration_country_id = v_fleet.country_id and upper(v.registration_number) = v_reg) then
    raise exception 'A vehicle with this registration number is already on SafeShift' using errcode = '23505';
  end if;
  if p_home_city is not null and not exists (select 1 from public.cities c where c.id = p_home_city and c.country_id = v_fleet.country_id) then
    raise exception 'Choose a city in the fleet''s country' using errcode = '22023';
  end if;

  insert into public.vehicles (
    country_id, home_city_id, owner_type, owner_fleet_id, vehicle_type_id, make_id, model_id, year,
    registration_number, registration_country_id, color, capacity_kg, capacity_m3, verification_status
  ) values (
    v_fleet.country_id, coalesce(p_home_city, v_fleet.primary_city_id), 'fleet', p_fleet, p_vehicle_type, p_make,
    p_model, p_year, v_reg, v_fleet.country_id, nullif(btrim(coalesce(p_color, '')), ''), p_capacity_kg,
    p_capacity_m3, 'pending'
  )
  returning id into v_id;

  insert into public.fleet_vehicles (fleet_id, vehicle_id) values (p_fleet, v_id);

  perform private.audit_admin_change('insert', 'vehicles', v_id, null,
    jsonb_build_object('operation', 'fleet_add_vehicle', 'fleet_id', p_fleet, 'registration_number', v_reg));
  return v_id;
end;
$$;

-- Retires a vehicle from service (or brings it back).
create or replace function public.fleet_set_vehicle_active(p_fleet uuid, p_vehicle uuid, p_active boolean, p_reason text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_vehicles');
  if not private.fleet_has_vehicle(p_fleet, p_vehicle) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if not p_active then
    if length(btrim(coalesce(p_reason, ''))) < 3 then
      raise exception 'Give a reason of at least 3 characters' using errcode = '22023';
    end if;
    if exists (select 1 from public.jobs j where j.vehicle_id = p_vehicle
                and j.status not in ('completed', 'cancelled', 'requested', 'quoted')) then
      raise exception 'This vehicle is on a job. Retire it once the job is finished' using errcode = '23514';
    end if;
    update public.vehicle_assignments
       set is_active = false, unassigned_at = now(), unassign_reason = 'Vehicle retired: ' || btrim(p_reason)
     where vehicle_id = p_vehicle and is_active;
    update public.drivers set current_vehicle_id = null where current_vehicle_id = p_vehicle;
  end if;
  update public.vehicles set is_active = p_active where id = p_vehicle;
  perform private.audit_admin_change('update', 'vehicles', p_vehicle, null,
    jsonb_build_object('operation', case when p_active then 'fleet_reactivate_vehicle' else 'fleet_retire_vehicle' end,
                       'fleet_id', p_fleet, 'reason', nullif(btrim(coalesce(p_reason, '')), '')));
end;
$$;

-- Gives a vehicle to a driver. A driver drives one vehicle at a time and a
-- vehicle has one driver at a time; earlier assignments end.
create or replace function public.fleet_assign_vehicle(p_fleet uuid, p_vehicle uuid, p_driver uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_vehicles');
  if not private.fleet_has_vehicle(p_fleet, p_vehicle) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.vehicles v where v.id = p_vehicle and v.is_active) then
    raise exception 'This vehicle is retired' using errcode = '23514';
  end if;
  if not private.fleet_has_driver(p_fleet, p_driver) then
    raise exception 'This driver is not in your fleet' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.vehicle_assignments va where va.vehicle_id = p_vehicle and va.driver_id = p_driver and va.is_active) then
    return;
  end if;
  if private.driver_active_job_count(p_driver) > 0
     or exists (select 1 from public.jobs j where j.vehicle_id = p_vehicle
                 and j.status not in ('completed', 'cancelled', 'requested', 'quoted')) then
    raise exception 'The driver or the vehicle is on a job. Change it once the job is finished' using errcode = '23514';
  end if;

  update public.vehicle_assignments
     set is_active = false, unassigned_at = now(), unassign_reason = 'Reassigned by the fleet'
   where (vehicle_id = p_vehicle or driver_id = p_driver) and is_active;
  update public.drivers set current_vehicle_id = null where current_vehicle_id = p_vehicle and id <> p_driver;
  insert into public.vehicle_assignments (vehicle_id, driver_id, assigned_by) values (p_vehicle, p_driver, auth.uid());
  update public.drivers set current_vehicle_id = p_vehicle where id = p_driver;

  perform private.audit_admin_change('update', 'vehicle_assignments', p_vehicle, null,
    jsonb_build_object('operation', 'fleet_assign_vehicle', 'fleet_id', p_fleet, 'driver_id', p_driver));
end;
$$;

create or replace function public.fleet_unassign_vehicle(p_fleet uuid, p_vehicle uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_vehicles');
  if not private.fleet_has_vehicle(p_fleet, p_vehicle) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.jobs j where j.vehicle_id = p_vehicle
              and j.status not in ('completed', 'cancelled', 'requested', 'quoted')) then
    raise exception 'This vehicle is on a job. Change it once the job is finished' using errcode = '23514';
  end if;
  update public.vehicle_assignments
     set is_active = false, unassigned_at = now(), unassign_reason = 'Unassigned by the fleet'
   where vehicle_id = p_vehicle and is_active;
  update public.drivers set current_vehicle_id = null where current_vehicle_id = p_vehicle;
  perform private.audit_admin_change('update', 'vehicle_assignments', p_vehicle, null,
    jsonb_build_object('operation', 'fleet_unassign_vehicle', 'fleet_id', p_fleet));
end;
$$;

-- Document types that apply to a driver or a vehicle in the fleet's country.
create or replace function public.fleet_document_types(p_fleet uuid, p_kind text)
returns table (id uuid, code text, name text, has_expiry boolean, is_required boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets := private.fleet_require(p_fleet, 'view_fleet', true);
begin
  return query
    select dt.id, dt.code, dt.name, dt.has_expiry, dt.is_required
      from public.document_types dt
     where dt.is_active
       and dt.applies_to in (p_kind, 'both')
       and (dt.country_id is null or dt.country_id = v_fleet.country_id)
     order by dt.is_required desc, dt.name;
end;
$$;

-- A driver's or a vehicle's current and earlier documents.
create or replace function public.fleet_documents(p_fleet uuid, p_kind text, p_subject uuid)
returns table (
  id uuid, document_type text, document_number text, issued_at date, expires_at date, file_path text,
  file_mime_type text, verification_status text, rejection_reason text, is_current boolean, created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'view_fleet', true);
  if p_kind = 'driver' then
    if not exists (select 1 from public.fleet_members fm where fm.fleet_id = p_fleet and fm.driver_id = p_subject) then
      raise exception 'This driver is not in your fleet' using errcode = 'P0002';
    end if;
    perform public.log_pii_select(p_subject, 'driver_documents', 'document_number,file_path');
    return query
      select d.id, t.name, d.document_number, d.issued_at, d.expires_at, d.file_path, d.file_mime_type,
             d.verification_status::text, d.rejection_reason, d.is_current, d.created_at
        from public.driver_documents d join public.document_types t on t.id = d.document_type_id
       where d.driver_id = p_subject
       order by d.is_current desc, d.created_at desc;
  elsif p_kind = 'vehicle' then
    if not private.fleet_has_vehicle(p_fleet, p_subject) then
      raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
    end if;
    return query
      select d.id, t.name, d.document_number, d.issued_at, d.expires_at, d.file_path, d.file_mime_type,
             d.verification_status::text, d.rejection_reason, d.is_current, d.created_at
        from public.vehicle_documents d join public.document_types t on t.id = d.document_type_id
       where d.vehicle_id = p_subject
       order by d.is_current desc, d.created_at desc;
  else
    raise exception 'Unknown document owner' using errcode = '22023';
  end if;
end;
$$;

-- Records an uploaded document (the file is already in storage under the
-- driver's or vehicle's folder), replaces the previous one of that type, and
-- makes sure a verification request is open.
create or replace function public.fleet_add_document(
  p_fleet uuid,
  p_kind text,
  p_subject uuid,
  p_document_type uuid,
  p_file_path text,
  p_file_mime_type text,
  p_file_size_bytes bigint,
  p_document_number text default null,
  p_issued_at date default null,
  p_expires_at date default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_previous uuid;
  v_request_type text;
begin
  perform private.fleet_require(p_fleet, case when p_kind = 'driver' then 'manage_fleet_drivers' else 'manage_fleet_vehicles' end);
  if p_kind not in ('driver', 'vehicle') then
    raise exception 'Unknown document owner' using errcode = '22023';
  end if;
  if p_kind = 'driver' and not private.fleet_has_driver(p_fleet, p_subject) then
    raise exception 'This driver is not in your fleet' using errcode = 'P0002';
  end if;
  if p_kind = 'vehicle' and not private.fleet_has_vehicle(p_fleet, p_subject) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if coalesce(p_file_path, '') not like p_subject::text || '/%' or p_file_path like '%..%' then
    raise exception 'The file is not in this %''s folder', p_kind using errcode = '22023';
  end if;
  if not exists (select 1 from public.document_types t where t.id = p_document_type and t.is_active
                  and t.applies_to in (p_kind, 'both')) then
    raise exception 'Choose a document type for a %', p_kind using errcode = '22023';
  end if;
  if p_expires_at is not null and p_expires_at < current_date then
    raise exception 'This document has already expired' using errcode = '22023';
  end if;

  if p_kind = 'driver' then
    select id into v_previous from public.driver_documents
     where driver_id = p_subject and document_type_id = p_document_type and is_current
     order by created_at desc limit 1;
    insert into public.driver_documents (
      driver_id, document_type_id, document_number, issued_at, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status
    ) values (
      p_subject, p_document_type, nullif(btrim(coalesce(p_document_number, '')), ''), p_issued_at, p_expires_at,
      p_file_path, p_file_mime_type, p_file_size_bytes, 'pending'
    ) returning id into v_id;
    update public.driver_documents set is_current = false, superseded_by = v_id
     where driver_id = p_subject and document_type_id = p_document_type and is_current and id <> v_id;
    v_request_type := 'driver_verification';
  else
    select id into v_previous from public.vehicle_documents
     where vehicle_id = p_subject and document_type_id = p_document_type and is_current
     order by created_at desc limit 1;
    insert into public.vehicle_documents (
      vehicle_id, document_type_id, document_number, issued_at, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status
    ) values (
      p_subject, p_document_type, nullif(btrim(coalesce(p_document_number, '')), ''), p_issued_at, p_expires_at,
      p_file_path, p_file_mime_type, p_file_size_bytes, 'pending'
    ) returning id into v_id;
    update public.vehicle_documents set is_current = false, superseded_by = v_id
     where vehicle_id = p_subject and document_type_id = p_document_type and is_current and id <> v_id;
    v_request_type := 'vehicle_verification';
  end if;

  -- One open review per driver or vehicle; a replaced document of an already
  -- verified subject is a renewal.
  if not exists (
    select 1 from public.verification_requests vr
     where vr.status in ('pending', 'in_review')
       and ((p_kind = 'driver' and vr.driver_id = p_subject) or (p_kind = 'vehicle' and vr.vehicle_id = p_subject))
  ) then
    insert into public.verification_requests (request_type, driver_id, vehicle_id, requested_by, status, priority)
    values (
      case when v_previous is not null and (
        (p_kind = 'driver' and exists (select 1 from public.drivers d where d.id = p_subject and d.verification_status = 'verified'))
        or (p_kind = 'vehicle' and exists (select 1 from public.vehicles v where v.id = p_subject and v.verification_status = 'verified'))
      ) then 'document_renewal' else v_request_type end,
      case when p_kind = 'driver' then p_subject end,
      case when p_kind = 'vehicle' then p_subject end,
      auth.uid(), 'pending', 'normal');
  end if;

  perform private.audit_admin_change('insert', p_kind || '_documents', v_id, null,
    jsonb_build_object('operation', 'fleet_add_document', 'fleet_id', p_fleet, 'subject', p_subject,
                       'document_type_id', p_document_type));
  return v_id;
end;
$$;

-- The fleet's jobs: those done by its drivers while they were in the fleet.
create or replace function public.fleet_jobs(
  p_fleet uuid,
  p_scope text default 'active',
  p_from timestamptz default null,
  p_to timestamptz default null,
  p_limit integer default 100
)
returns table (
  job_id uuid, status text, created_at timestamptz, completed_at timestamptz, driver_id uuid, driver_name text,
  vehicle_registration text, pickup_address text, destination_address text, amount numeric, currency_code text,
  payment_status text, driver_lat double precision, driver_lng double precision, location_updated_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'view_fleet', true);
  return query
    select j.id, j.status::text, j.created_at, j.completed_at, j.driver_id,
           coalesce(p.full_name, p.display_name), v.registration_number,
           qr.pickup_address, qr.destination_address,
           coalesce(j.final_amount, q.total), coalesce(j.final_currency_code, q.currency_code)::text,
           j.payment_status::text,
           case when p_scope = 'active' and d.current_location is not null
                then extensions.st_y(d.current_location::extensions.geometry) end,
           case when p_scope = 'active' and d.current_location is not null
                then extensions.st_x(d.current_location::extensions.geometry) end,
           case when p_scope = 'active' then d.location_updated_at end
      from public.jobs j
      join public.fleet_members fm
        on fm.driver_id = j.driver_id and fm.fleet_id = p_fleet
       and j.created_at >= fm.joined_at and (fm.left_at is null or j.created_at <= fm.left_at)
      left join public.drivers d on d.id = j.driver_id
      left join public.profiles p on p.id = j.driver_id
      left join public.vehicles v on v.id = j.vehicle_id
      left join public.quotes q on q.id = j.quote_id
      left join public.quote_requests qr on qr.id = q.quote_request_id
     where case p_scope
             when 'active' then j.status not in ('completed', 'cancelled', 'requested', 'quoted')
             when 'completed' then j.status = 'completed'
             when 'cancelled' then j.status = 'cancelled'
             else true
           end
       and (p_from is null or j.created_at >= p_from)
       and (p_to is null or j.created_at < p_to)
     order by j.created_at desc
     limit least(greatest(coalesce(p_limit, 100), 1), 500);
end;
$$;

-- Earnings for a period: totals, per driver, and the payouts to the fleet.
create or replace function public.fleet_earnings(p_fleet uuid, p_from timestamptz, p_to timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'view_fleet_earnings', true);
  if p_from is null or p_to is null or p_to <= p_from then
    raise exception 'Choose a valid period' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'totals', (select jsonb_build_object(
        'jobs', count(*),
        'gross', coalesce(sum(cl.driver_gross_earning), 0),
        'commission', coalesce(sum(cl.commission_amount), 0),
        'withholding', coalesce(sum(cl.withholding_tax_amount), 0),
        'net', coalesce(sum(cl.driver_net_earning - cl.withholding_tax_amount), 0),
        'paid', coalesce(sum(cl.driver_net_earning - cl.withholding_tax_amount)
                 filter (where exists (select 1 from public.payout_items pi join public.payouts po on po.id = pi.payout_id
                                        where pi.commission_ledger_id = cl.id and po.status = 'completed')), 0),
        'refunded_jobs', 0,
        'currency', max(cl.currency_code))
      from public.fleet_billing_events fbe
      join public.commission_ledger cl on cl.id = fbe.commission_ledger_id and cl.calculated_at = fbe.commission_calculated_at
      where fbe.fleet_id = p_fleet and fbe.accrued_at >= p_from and fbe.accrued_at < p_to and not cl.is_refunded),
    'drivers', coalesce((select jsonb_agg(x order by x.net desc) from (
        select cl.driver_id, (select coalesce(p.full_name, p.display_name) from public.profiles p where p.id = cl.driver_id) as name,
               count(*) jobs, sum(cl.driver_gross_earning) gross, sum(cl.commission_amount) commission,
               sum(cl.driver_net_earning - cl.withholding_tax_amount) net
          from public.fleet_billing_events fbe
          join public.commission_ledger cl on cl.id = fbe.commission_ledger_id and cl.calculated_at = fbe.commission_calculated_at
         where fbe.fleet_id = p_fleet and fbe.accrued_at >= p_from and fbe.accrued_at < p_to and not cl.is_refunded
         group by cl.driver_id) x), '[]'::jsonb),
    'payouts', coalesce((select jsonb_agg(jsonb_build_object(
          'id', po.id, 'driver_id', po.driver_id,
          'driver_name', (select coalesce(p.full_name, p.display_name) from public.profiles p where p.id = po.driver_id),
          'period_start', po.period_start, 'period_end', po.period_end, 'net_amount', po.net_amount,
          'currency_code', po.currency_code, 'status', po.status, 'completed_at', po.completed_at,
          'provider_reference', po.provider_reference) order by po.period_start desc, po.created_at desc)
        from public.payouts po
       where po.fleet_id = p_fleet and po.period_end > p_from and po.period_start < p_to), '[]'::jsonb)
  );
end;
$$;

-- Per-job statement lines for a period (for the CSV export).
create or replace function public.fleet_statement(p_fleet uuid, p_from timestamptz, p_to timestamptz)
returns table (
  accrued_at timestamptz, job_id uuid, driver_name text, gross numeric, commission numeric,
  withholding numeric, net numeric, currency_code text, payout_status text, refunded boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'view_fleet_earnings', true);
  return query
    select fbe.accrued_at, fbe.job_id,
           (select coalesce(p.full_name, p.display_name) from public.profiles p where p.id = cl.driver_id),
           cl.driver_gross_earning, cl.commission_amount, cl.withholding_tax_amount,
           cl.driver_net_earning - cl.withholding_tax_amount, cl.currency_code::text,
           coalesce((select po.status from public.payout_items pi join public.payouts po on po.id = pi.payout_id
                      where pi.commission_ledger_id = cl.id limit 1), 'not_yet_paid'),
           cl.is_refunded
      from public.fleet_billing_events fbe
      join public.commission_ledger cl on cl.id = fbe.commission_ledger_id and cl.calculated_at = fbe.commission_calculated_at
     where fbe.fleet_id = p_fleet and fbe.accrued_at >= p_from and fbe.accrued_at < p_to
     order by fbe.accrued_at;
end;
$$;

-- The fleet's details and payout account, for the settings page.
create or replace function public.fleet_profile(p_fleet uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets := private.fleet_require(p_fleet, 'view_fleet', true);
begin
  return jsonb_build_object(
    'id', v_fleet.id, 'name', v_fleet.name, 'trading_name', v_fleet.trading_name,
    'registration_number', v_fleet.registration_number, 'tax_id', v_fleet.tax_id,
    'contact_email', v_fleet.contact_email, 'contact_phone', v_fleet.contact_phone,
    'payout_phone', v_fleet.payout_phone, 'payout_provider_id', v_fleet.payout_provider_id,
    'primary_city_id', v_fleet.primary_city_id, 'country_id', v_fleet.country_id,
    'commission_rate_override', v_fleet.commission_rate_override, 'verified_at', v_fleet.verified_at,
    'is_active', v_fleet.is_active,
    'providers', coalesce((select jsonb_agg(jsonb_build_object('id', pp.id, 'name', pp.name) order by pp.name)
        from public.payment_providers pp
       where pp.country_id = v_fleet.country_id and pp.is_active and pp.supports_payouts), '[]'::jsonb),
    'cities', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.name)
        from public.cities c where c.country_id = v_fleet.country_id and c.is_active), '[]'::jsonb)
  );
end;
$$;

create or replace function public.fleet_update_profile(
  p_fleet uuid,
  p_trading_name text,
  p_tax_id text,
  p_contact_email text,
  p_contact_phone text,
  p_payout_phone text,
  p_payout_provider uuid,
  p_primary_city uuid
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_fleet public.fleets := private.fleet_require(p_fleet, 'manage_fleet_profile');
  v_email text := nullif(lower(btrim(coalesce(p_contact_email, ''))), '');
  v_phone text := nullif(regexp_replace(coalesce(p_contact_phone, ''), '[\s-]', '', 'g'), '');
  v_payout text := nullif(regexp_replace(coalesce(p_payout_phone, ''), '[\s-]', '', 'g'), '');
begin
  if v_email is not null and v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then
    raise exception 'Enter a valid contact email' using errcode = '22023';
  end if;
  if v_phone is not null and v_phone !~ '^\+[1-9][0-9]{7,14}$' then
    raise exception 'Enter the contact phone with the country code, for example +255712345678' using errcode = '22023';
  end if;
  if v_payout is not null and v_payout !~ '^\+[1-9][0-9]{7,14}$' then
    raise exception 'Enter the payout phone with the country code, for example +255712345678' using errcode = '22023';
  end if;
  if p_payout_provider is not null and not exists (
    select 1 from public.payment_providers pp
     where pp.id = p_payout_provider and pp.country_id = v_fleet.country_id and pp.is_active and pp.supports_payouts) then
    raise exception 'Choose a payout provider available in your country' using errcode = '22023';
  end if;
  if p_primary_city is not null and not exists (
    select 1 from public.cities c where c.id = p_primary_city and c.country_id = v_fleet.country_id and c.is_active) then
    raise exception 'Choose an active city in your country' using errcode = '22023';
  end if;

  update public.fleets set
    trading_name = nullif(btrim(coalesce(p_trading_name, '')), ''),
    tax_id = nullif(btrim(coalesce(p_tax_id, '')), ''),
    contact_email = v_email,
    contact_phone = v_phone,
    payout_phone = v_payout,
    payout_provider_id = p_payout_provider,
    primary_city_id = coalesce(p_primary_city, primary_city_id)
  where id = p_fleet;

  -- A changed payout account is the change most worth tracing.
  perform private.audit_admin_change('update', 'fleets', p_fleet,
    jsonb_build_object('payout_phone', v_fleet.payout_phone, 'payout_provider_id', v_fleet.payout_provider_id,
                       'contact_email', v_fleet.contact_email, 'contact_phone', v_fleet.contact_phone),
    jsonb_build_object('operation', 'fleet_update_profile', 'payout_phone', v_payout,
                       'payout_provider_id', p_payout_provider, 'contact_email', v_email, 'contact_phone', v_phone));
end;
$$;

-- Grants for the owner operations.
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.fleet_my_fleets()',
    'public.fleet_overview(uuid)',
    'public.fleet_driver_list(uuid)',
    'public.fleet_remove_driver(uuid, uuid, text)',
    'public.fleet_vehicle_list(uuid)',
    'public.fleet_add_vehicle(uuid, uuid, text, numeric, uuid, uuid, smallint, text, numeric, uuid)',
    'public.fleet_set_vehicle_active(uuid, uuid, boolean, text)',
    'public.fleet_assign_vehicle(uuid, uuid, uuid)',
    'public.fleet_unassign_vehicle(uuid, uuid)',
    'public.fleet_document_types(uuid, text)',
    'public.fleet_documents(uuid, text, uuid)',
    'public.fleet_add_document(uuid, text, uuid, uuid, text, text, bigint, text, date, date)',
    'public.fleet_jobs(uuid, text, timestamptz, timestamptz, integer)',
    'public.fleet_earnings(uuid, timestamptz, timestamptz)',
    'public.fleet_statement(uuid, timestamptz, timestamptz)',
    'public.fleet_profile(uuid)',
    'public.fleet_update_profile(uuid, text, text, text, text, text, uuid, uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 7. Storage: owners upload documents for their drivers and vehicles
-- ----------------------------------------------------------------------------
drop policy if exists driver_documents_storage_fleet_owner_insert on storage.objects;
create policy driver_documents_storage_fleet_owner_insert
  on storage.objects for insert to authenticated
  with check (bucket_id = 'driver-documents' and public.owns_fleet_driver_folder((storage.foldername(name))[1]));

drop policy if exists driver_documents_storage_fleet_owner_select on storage.objects;
create policy driver_documents_storage_fleet_owner_select
  on storage.objects for select to authenticated
  using (bucket_id = 'driver-documents' and public.owns_fleet_driver_folder((storage.foldername(name))[1]));

drop policy if exists vehicle_documents_storage_fleet_owner_insert on storage.objects;
create policy vehicle_documents_storage_fleet_owner_insert
  on storage.objects for insert to authenticated
  with check (bucket_id = 'vehicle-documents' and public.owns_fleet_vehicle_folder((storage.foldername(name))[1]));

drop policy if exists vehicle_documents_storage_fleet_owner_select on storage.objects;
create policy vehicle_documents_storage_fleet_owner_select
  on storage.objects for select to authenticated
  using (bucket_id = 'vehicle-documents' and public.owns_fleet_vehicle_folder((storage.foldername(name))[1]));
