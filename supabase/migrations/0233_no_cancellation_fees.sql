-- 0233_no_cancellation_fees.sql
--
-- Cancellation fees are out of this phase. Nothing ever collected them: they
-- were only written on the job. A paid job that is cancelled is refunded in full.
--
-- The customer can cancel until the driver sets off for the destination.

create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text)
returns void
language plpgsql
as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old) <> 1 then
    raise exception '%: expected passage not found exactly once: %', p_fn, p_old;
  end if;
  execute replace(v_def, p_old, p_new);
end $$;

CREATE OR REPLACE FUNCTION public.job_cancel(p_job_id uuid, p_cancelled_by uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor          uuid := auth.uid();
  v_job            public.jobs%rowtype;
  v_quote          public.quotes%rowtype;
  v_role           public.user_role;
  v_refund         numeric(14,2) := 0;
  v_currency       char(3);
  v_refund_status  text;
  v_never_matched  boolean := false;
begin
  if p_job_id is null or p_cancelled_by is null then
    raise exception 'job and cancelling profile are required' using errcode = '22004';
  end if;

  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'a cancellation reason is required' using errcode = '22023';
  end if;

  if not (
    private.is_service_context()
    or (v_actor is not null and p_cancelled_by = v_actor)
    or public.has_permission('assign_drivers')
  ) then
    raise exception 'not authorised to cancel this job' using errcode = '42501';
  end if;

  select * into v_job
  from public.jobs
  where id = p_job_id
  for update;

  if not found then
    raise exception 'job % not found', p_job_id using errcode = 'P0002';
  end if;

  if v_job.status in ('completed', 'cancelled', 'disputed') then
    raise exception 'job % cannot be cancelled in status %', p_job_id, v_job.status
      using errcode = '23514';
  end if;

  if p_cancelled_by = v_job.customer_id then
    v_role := 'customer';
  elsif p_cancelled_by = v_job.driver_id then
    v_role := 'driver';
  elsif private.is_service_context() or public.has_permission('assign_drivers') then
    v_role := 'admin';
  else
    raise exception 'profile % is not a party to job %', p_cancelled_by, p_job_id
      using errcode = '42501';
  end if;

  -- Once the driver sets off for the destination only staff may stop the
  -- move: a cancelled job can no longer be charged.
  if not (private.is_service_context() or public.has_permission('assign_drivers'))
     and (v_job.status = 'delivered'
          or (v_role = 'customer' and v_job.status in ('in_transit', 'arrived_destination')))
  then
    raise exception 'the driver is already heading to the destination; contact support to stop this move'
      using errcode = '23514';
  end if;

  v_never_matched := v_job.driver_id is null and v_job.accepted_at is null;

  select * into v_quote
  from public.quotes
  where id = v_job.quote_id;

  v_currency := coalesce(v_job.final_currency_code, v_quote.currency_code);

  if v_job.payment_status in ('paid', 'partially_refunded') then
    v_refund := round(
      coalesce(v_job.final_amount, v_quote.total, 0),
      2
    );
    v_refund_status := 'pending';
  else
    v_refund := 0;
    v_refund_status := 'not_applicable';
  end if;

  update public.jobs
     set status = 'cancelled',
         cancelled_at = now()
   where id = p_job_id;

  -- Any offer still open is dead the moment the job is cancelled. Without
  -- this, drivers keep seeing a request they can no longer win.
  update public.job_offers
     set response = 'auto_reassigned',
         responded_at = now(),
         decline_reason = 'Job cancelled before a driver accepted'
   where job_id = p_job_id
     and response = 'pending';

  insert into public.job_cancellations (
    job_id, cancelled_by, canceller_role, reason,
    refund_amount, currency_code, refund_status, notes
  ) values (
    p_job_id, p_cancelled_by, v_role, p_reason,
    v_refund, v_currency, v_refund_status, p_reason
  );

  insert into public.job_status_history (
    job_id, from_status, to_status, changed_by, reason
  ) values (
    p_job_id, v_job.status, 'cancelled', p_cancelled_by, p_reason
  );

  insert into public.job_events (job_id, event_type, actor_id, details)
  values (
    p_job_id,
    'cancelled',
    p_cancelled_by,
    jsonb_build_object(
      'canceller_role', v_role,
      'refund_amount', v_refund,
      'refund_status', v_refund_status,
      'currency_code', v_currency,
      'never_matched', v_never_matched,
      'reason', p_reason
    )
  );
end;
$function$;

comment on function public.job_cancel(uuid, uuid, text) is
  'Cancels a job, closes pending offers, records the refund due when it was paid, and writes history and events.';

-- Whether the customer may still cancel. Read-only.
create or replace function public.job_cancellation_preview(p_job_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $$
declare
  v_job public.jobs%rowtype;
begin
  select * into v_job from public.jobs where id = p_job_id;
  if not found then
    raise exception 'job % not found', p_job_id using errcode = 'P0002';
  end if;

  if not (private.is_service_context() or auth.uid() = v_job.customer_id) then
    raise exception 'not authorised to view job %', p_job_id using errcode = '42501';
  end if;

  if v_job.status in ('in_transit', 'arrived_destination', 'delivered', 'completed', 'cancelled', 'disputed') then
    return jsonb_build_object('cancellable', false, 'status', v_job.status);
  end if;

  return jsonb_build_object(
    'cancellable', true,
    'status', v_job.status,
    'driver_assigned', v_job.driver_id is not null
  );
end;
$$;

select pg_temp.patch('private.prepare_job_insert()', $old$    new.cancellation_policy_applied := null;
    new.cancellation_fee := 0;
$old$, '');
select pg_temp.patch('public.config_permission_keys()', $old$    'manage_cancellation_policies',
$old$, '');
select pg_temp.patch('public.job_request_dispatch(uuid)', $old$ Nobody accepted it, so job_cancel waives any fee.$old$, '');

-- Its result loses a column, so it is dropped and created again.
drop function public.customer_job(uuid);
CREATE OR REPLACE FUNCTION public.customer_job(p_job_id uuid)
 RETURNS TABLE(job_id uuid, status job_status, pickup_address text, destination_address text, pickup_lat double precision, pickup_lng double precision, destination_lat double precision, destination_lng double precision, final_amount numeric, currency_code character, distance_km numeric, created_at timestamp with time zone, scheduled_at timestamp with time zone, accepted_at timestamp with time zone, completed_at timestamp with time zone, cancelled_at timestamp with time zone, cancellation_reason text, dispatch_attempts smallint, last_dispatched_at timestamp with time zone, driver_id uuid, driver_name text, driver_phone text, driver_rating numeric, driver_verified boolean, driver_lat double precision, driver_lng double precision, driver_location_updated_at timestamp with time zone, driver_location_fresh boolean, vehicle_type text, vehicle_type_id uuid, vehicle_type_icon_url text, cargo_type text, cargo_type_id uuid, cargo_type_icon_url text, cargo_description text, cargo_weight_kg numeric, declared_value_tzs numeric, cargo_photo_paths text[], payment_method payment_method)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    j.id,
    j.status,
    qr.pickup_address,
    qr.destination_address,
    extensions.ST_Y(qr.pickup_location::extensions.geometry),
    extensions.ST_X(qr.pickup_location::extensions.geometry),
    extensions.ST_Y(qr.destination_location::extensions.geometry),
    extensions.ST_X(qr.destination_location::extensions.geometry),
    coalesce(j.final_amount, q.total),
    coalesce(j.final_currency_code, q.currency_code),
    j.distance_km,
    j.created_at,
    j.scheduled_at,
    j.accepted_at,
    j.completed_at,
    j.cancelled_at,
    jc.reason,
    j.dispatch_attempts,
    j.last_dispatched_at,
    j.driver_id,
    coalesce(dp.full_name, dp.display_name),
    dp.phone,
    d.rating,
    d.verification_status = 'verified',
    case when j.status not between 'accepted' and 'arrived_destination' or d.current_location is null then null
         else extensions.ST_Y(d.current_location::extensions.geometry) end,
    case when j.status not between 'accepted' and 'arrived_destination' or d.current_location is null then null
         else extensions.ST_X(d.current_location::extensions.geometry) end,
    case when j.status between 'accepted' and 'arrived_destination' then d.location_updated_at end,
    j.status between 'accepted' and 'arrived_destination' and d.location_updated_at > now() - interval '5 minutes',
    vt.name,
    vt.id,
    vt.icon_url,
    ct.name,
    ct.id,
    ct.icon_url,
    qr.cargo_description,
    qr.cargo_weight_kg,
    qr.declared_value_tzs,
    qr.cargo_photo_paths,
    j.payment_method
  from public.jobs j
  join public.quotes q on q.id = j.quote_id
  join public.quote_requests qr on qr.id = q.quote_request_id
  left join public.profiles dp on dp.id = j.driver_id
  left join public.drivers d on d.id = j.driver_id
  left join public.vehicle_types vt on vt.id = qr.vehicle_type_id
  left join public.cargo_types ct on ct.id = qr.cargo_type_id
  left join lateral (
    select c.reason
    from public.job_cancellations c
    where c.job_id = j.id
    order by c.created_at desc
    limit 1
  ) jc on true
  where j.id = p_job_id
    and (
      j.customer_id = auth.uid()
      or j.driver_id = auth.uid()
      or public.has_permission('view_all_jobs')
    );
$function$;
comment on function public.customer_job(uuid) is
  'Single flattened job for customer tracking/deep links. Participants and staff only.';
revoke all on function public.customer_job(uuid) from public, anon;
grant execute on function public.customer_job(uuid) to authenticated, service_role;

alter table public.jobs
  drop column cancellation_policy_applied,
  drop column cancellation_fee;
alter table public.job_cancellations
  drop column cancellation_policy_id,
  drop column fee_applied;
drop table public.cancellation_policies;
delete from public.admin_permissions_catalog where permission_key = 'manage_cancellation_policies';

-- Neither fees nor withholding (0232) can be booked by mistake.
alter table public.refunds
  drop constraint refunds_type_check,
  add constraint refunds_type_check check (refund_type in ('full', 'partial', 'goodwill'));
alter table public.wallet_transactions
  drop constraint wallet_transactions_type_check,
  add constraint wallet_transactions_type_check check (transaction_type in (
    'topup', 'payment', 'refund', 'driver_earning', 'commission_deduction', 'payout',
    'promo_credit', 'adjustment'));
