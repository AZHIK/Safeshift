-- 0219_service_types.sql
--
-- SafeShift's main services. Every quote and job now says which service it
-- belongs to, plus a small per-service detail object:
--
--   kuhama        house or office move (scheduled, crew, inventory)
--   after_shopping take goods home from a market or shop (instant)
--   tuma_mkoani   home -> bus office, for goods travelling upcountry
--   pokea_mkoani  bus office -> final destination, for goods from upcountry
--   delivery      a business delivers to its customer
--
-- 'general' covers every quote and job made before services existed and any
-- booking that does not pick a service.
--
-- The quote RPC is unchanged: the quote-calculate Edge Function prices the
-- route as before and then attaches the service with quote_set_service().
-- The job copies the service from its quote when it is created and nobody
-- can change it afterwards.

-- ----------------------------------------------------------------------------
-- 1. Enum
-- ----------------------------------------------------------------------------
create type public.service_type as enum (
  'general',
  'kuhama',
  'after_shopping',
  'tuma_mkoani',
  'pokea_mkoani',
  'delivery'
);

comment on type public.service_type is
  'The SafeShift service a quote or job belongs to. general = no specific service (legacy bookings).';

-- ----------------------------------------------------------------------------
-- 2. Service catalogue (admin-managed switches and booking rules)
-- ----------------------------------------------------------------------------
create table public.service_catalog (
  service_type      public.service_type primary key,
  name_en           text not null,
  name_sw           text not null,
  description_en    text not null,
  description_sw    text not null,
  icon              text not null,
  display_order     integer not null default 0,
  is_active         boolean not null default true,
  dispatch_mode     text not null,
  requires_schedule boolean not null default false,
  min_lead_minutes  integer not null default 0,
  default_loading_help   boolean not null default false,
  default_unloading_help boolean not null default false,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),

  constraint service_catalog_dispatch_mode_check check (
    dispatch_mode in ('instant', 'scheduled', 'deadline', 'on_arrival')
  ),
  constraint service_catalog_lead_check check (min_lead_minutes >= 0),
  constraint service_catalog_names_check check (
    length(btrim(name_en)) > 0 and length(btrim(name_sw)) > 0
  )
);

comment on table public.service_catalog is
  'The services customers can book. is_active hides a service; requires_schedule and min_lead_minutes are enforced on its quotes.';
comment on column public.service_catalog.dispatch_mode is
  'instant = match now; scheduled = booked ahead; deadline = must reach a terminal before a cut-off; on_arrival = dispatch once goods arrive.';

create trigger trg_service_catalog_updated_at before update on public.service_catalog
  for each row execute function public.set_updated_at();

alter table public.service_catalog enable row level security;

create policy service_catalog_select_authenticated on public.service_catalog
  for select to authenticated using (true);
create policy service_catalog_manage on public.service_catalog
  for all to authenticated
  using ((select public.has_permission('manage_cargo_catalog')))
  with check ((select public.has_permission('manage_cargo_catalog')));

grant select on public.service_catalog to authenticated;
grant insert, update, delete on public.service_catalog to authenticated;

insert into public.service_catalog (
  service_type, name_en, name_sw, description_en, description_sw, icon, display_order,
  dispatch_mode, requires_schedule, min_lead_minutes, default_loading_help, default_unloading_help
) values
  ('kuhama', 'Moving', 'Kuhama',
   'Move your house or office with a truck and helpers.',
   'Hamisha nyumba au ofisi kwa gari na wasaidizi.',
   'home_moving', 10, 'scheduled', true, 720, true, true),
  ('after_shopping', 'After shopping', 'Mzigo wa sokoni',
   'Take what you bought at the market or shop home.',
   'Peleka nyumbani ulichonunua sokoni au dukani.',
   'shopping', 20, 'instant', false, 0, false, false),
  ('tuma_mkoani', 'Send upcountry', 'Tuma mkoani',
   'We take your parcel to the bus office before the bus leaves.',
   'Tunapeleka mzigo wako ofisi ya basi kabla basi halijaondoka.',
   'bus_send', 30, 'deadline', false, 0, false, false),
  ('pokea_mkoani', 'Receive from upcountry', 'Pokea kutoka mkoani',
   'We collect your parcel from the bus office and bring it to you.',
   'Tunachukua mzigo wako ofisi ya basi na kukuletea.',
   'bus_receive', 40, 'on_arrival', false, 0, false, false),
  ('delivery', 'Delivery', 'Delivery',
   'Deliver an order to your customer.',
   'Peleka oda kwa mteja wako.',
   'delivery', 50, 'instant', false, 0, false, false);

-- ----------------------------------------------------------------------------
-- 3. Columns on quote_requests and jobs
-- ----------------------------------------------------------------------------
alter table public.quote_requests
  add column service_type public.service_type not null default 'general',
  add column service_details jsonb not null default '{}'::jsonb,
  add constraint quote_requests_service_details_object_check
    check (jsonb_typeof(service_details) = 'object');

alter table public.jobs
  add column service_type public.service_type not null default 'general',
  add column service_details jsonb not null default '{}'::jsonb,
  add constraint jobs_service_details_object_check
    check (jsonb_typeof(service_details) = 'object');

comment on column public.quote_requests.service_type is
  'Set by quote_set_service() right after pricing; general until then.';
comment on column public.jobs.service_type is
  'Copied from the quote request when the job is created; immutable.';
comment on column public.jobs.service_details is
  'Per-service booking details (move size, bus office, waybill, recipient, ...); immutable.';

create index jobs_service_type_idx on public.jobs (service_type, created_at desc);

-- ----------------------------------------------------------------------------
-- 4. Detail validation, shared by quote_set_service()
-- ----------------------------------------------------------------------------
create or replace function private.service_details_error(
  p_service public.service_type,
  p_details jsonb
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_missing text;
  v_required text[];
begin
  if p_details is null or jsonb_typeof(p_details) <> 'object' then
    return 'service details must be an object';
  end if;

  v_required := case p_service
    when 'kuhama' then array['move_kind', 'move_size']
    when 'tuma_mkoani' then array['bus_operator', 'destination_town', 'receiver_name', 'receiver_phone', 'freight_payer']
    when 'pokea_mkoani' then array['bus_operator', 'waybill_number', 'consignee_name']
    when 'delivery' then array['recipient_name', 'recipient_phone']
    else array[]::text[]
  end;

  select k into v_missing
    from unnest(v_required) k
   where coalesce(btrim(p_details ->> k), '') = ''
   limit 1;
  if v_missing is not null then
    return format('%s needs %s', p_service, v_missing);
  end if;

  if p_service = 'kuhama' and p_details ->> 'move_kind' not in ('house', 'office') then
    return 'move_kind must be house or office';
  end if;
  if p_service = 'tuma_mkoani'
     and p_details ->> 'freight_payer' not in ('customer', 'receiver') then
    return 'freight_payer must be customer or receiver';
  end if;
  if p_service = 'delivery' and p_details ? 'cod_amount_tzs'
     and (jsonb_typeof(p_details -> 'cod_amount_tzs') <> 'number'
          or (p_details ->> 'cod_amount_tzs')::numeric < 0) then
    return 'cod_amount_tzs must be a non-negative number';
  end if;

  return null;
end;
$$;

revoke all on function private.service_details_error(public.service_type, jsonb) from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 5. Attach the service to a freshly priced quote (service role only)
-- ----------------------------------------------------------------------------
create or replace function public.quote_set_service(
  p_quote_id uuid,
  p_service_type public.service_type,
  p_service_details jsonb default '{}'::jsonb
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_request public.quote_requests%rowtype;
  v_service public.service_catalog%rowtype;
  v_error   text;
begin
  select r.* into v_request
    from public.quotes q
    join public.quote_requests r on r.id = q.quote_request_id
   where q.id = p_quote_id
   for update of r;
  if not found then
    raise exception 'quote % does not exist', p_quote_id using errcode = 'P0002';
  end if;

  if exists (select 1 from public.jobs j where j.quote_id = p_quote_id) then
    raise exception 'quote % already has a job; its service cannot change', p_quote_id
      using errcode = '55000';
  end if;

  if p_service_type <> 'general' then
    select * into v_service from public.service_catalog where service_type = p_service_type;
    if not found or not v_service.is_active then
      raise exception '% is not available right now', p_service_type using errcode = '22023';
    end if;

    if v_service.requires_schedule and v_request.scheduled_at is null then
      raise exception '% must be booked for a date and time', p_service_type using errcode = '22023';
    end if;

    if v_service.min_lead_minutes > 0
       and coalesce(v_request.scheduled_at, now())
           < now() + make_interval(mins => v_service.min_lead_minutes) then
      raise exception '% must be booked at least % hours ahead',
        p_service_type, round(v_service.min_lead_minutes / 60.0, 1)
        using errcode = '22023';
    end if;
  end if;

  v_error := private.service_details_error(p_service_type, coalesce(p_service_details, '{}'::jsonb));
  if v_error is not null then
    raise exception '%', v_error using errcode = '22023';
  end if;

  update public.quote_requests
     set service_type = p_service_type,
         service_details = coalesce(p_service_details, '{}'::jsonb)
   where id = v_request.id;
end;
$$;

comment on function public.quote_set_service(uuid, public.service_type, jsonb) is
  'Attaches a service and its validated details to a quote that has no job yet. Called by quote-calculate with the service role.';

revoke all on function public.quote_set_service(uuid, public.service_type, jsonb) from public, anon, authenticated;
grant execute on function public.quote_set_service(uuid, public.service_type, jsonb) to service_role;

-- ----------------------------------------------------------------------------
-- 6. Jobs copy the service from their quote and keep it
-- ----------------------------------------------------------------------------
create or replace function private.job_service_from_quote()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select r.service_type, r.service_details
    into new.service_type, new.service_details
    from public.quotes q
    join public.quote_requests r on r.id = q.quote_request_id
   where q.id = new.quote_id;

  new.service_type := coalesce(new.service_type, 'general');
  new.service_details := coalesce(new.service_details, '{}'::jsonb);
  return new;
end;
$$;

revoke all on function private.job_service_from_quote() from public, anon, authenticated;

-- Fires after trg_jobs_prepare_insert (triggers run in name order).
create trigger trg_jobs_service_from_quote
  before insert on public.jobs
  for each row execute function private.job_service_from_quote();

create or replace function private.job_service_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.service_type is distinct from old.service_type
     or new.service_details is distinct from old.service_details then
    raise exception 'a job''s service cannot change after it is created'
      using errcode = '55000';
  end if;
  return new;
end;
$$;

revoke all on function private.job_service_immutable() from public, anon, authenticated;

create trigger trg_jobs_service_immutable
  before update of service_type, service_details on public.jobs
  for each row execute function private.job_service_immutable();

-- ----------------------------------------------------------------------------
-- 7. What the driver sees about the service
-- ----------------------------------------------------------------------------
-- The assigned driver sees every detail. A driver with a pending offer sees
-- the service and its non-personal details (move size, bus company, towns)
-- so they can judge the job, but not names, phone numbers or cash amounts.
create or replace function public.driver_job_service(p_job_id uuid)
returns table (
  service_type public.service_type,
  service_details jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    j.service_type,
    case
      when j.driver_id = auth.uid() then j.service_details
      else j.service_details
        - 'recipient_name' - 'recipient_phone' - 'receiver_name' - 'receiver_phone'
        - 'consignee_name' - 'shop_contact_phone' - 'cod_amount_tzs' - 'order_reference'
        - 'waybill_number'
    end
  from public.jobs j
  where j.id = p_job_id
    and (
      j.driver_id = auth.uid()
      or exists (
        select 1 from public.job_offers o
        where o.job_id = j.id
          and o.driver_id = auth.uid()
          and o.response = 'pending'
          and o.expires_at > now()
      )
    )
  limit 1;
$$;

comment on function public.driver_job_service(uuid) is
  'The service of a job the driver is assigned to (all details) or has a live offer for (no personal details).';

revoke all on function public.driver_job_service(uuid) from public, anon;
grant execute on function public.driver_job_service(uuid) to authenticated, service_role;
