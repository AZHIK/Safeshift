-- 0225_payment_integrity.sql
--
-- Closes ways to avoid paying, or to take a driver's money by mistake:
--   1. job_pay() marks a job paid on the caller's word and job_refund() lets a
--      customer refund themselves. Neither is used by an app: server only now.
--   2. A customer could cancel after the goods were loaded or delivered, and a
--      cancelled job can no longer be charged. job_cancel() now enforces the
--      rule job_cancellation_preview() already shows.
--   3. Two requests at once could send two prompts for the same job. The check
--      is now made while the job row is locked.
--   4. An abandoned prompt blocked the driver from recording cash forever. It
--      blocks only while the prompt can still be approved.
--   5. Refunding a duplicate charge took back the driver's earnings and marked
--      the job refunded, although the first payment still stands.

revoke execute on function public.job_pay(uuid, uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.job_refund(uuid, numeric, text, text) from public, anon, authenticated;

/* A prompt sent to the phone can be approved for this long (Snippe: 10 min). */
create or replace function private.job_has_open_prompt(p_job_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.payments p
     where p.job_id = p_job_id
       and p.payment_type = 'charge'
       and p.provider_status = 'pending'
       and p.created_at > now() - interval '10 minutes'
  );
$$;

/* job_pay_complete() writes this event when a paid job is charged again. */
create or replace function private.is_duplicate_charge(p_job_id uuid, p_payment_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.job_events e
     where e.job_id = p_job_id
       and e.details ->> 'stage' = 'duplicate_payment_needs_refund'
       and e.details ->> 'payment_id' = p_payment_id::text
  );
$$;

revoke all on function private.job_has_open_prompt(uuid) from public, anon, authenticated;
revoke all on function private.is_duplicate_charge(uuid, uuid) from public, anon, authenticated;

-- Replaces one passage of an existing function and stops if it is not there.
create function pg_temp.patch(p_fn regprocedure, p_old text, p_new text)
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

select pg_temp.patch('public.job_cancel(uuid,uuid,text)',
$old$  -- A job nobody ever accepted cannot have incurred a cancellation fee.$old$,
$new$  -- Once the goods are loaded only staff may stop the move: a cancelled job
  -- can no longer be charged.
  if not (private.is_service_context() or public.has_permission('assign_drivers'))
     and (v_job.status = 'delivered'
          or (v_role = 'customer' and v_job.status in ('loading', 'in_transit', 'arrived_destination')))
  then
    raise exception 'the goods are already with the driver; contact support to stop this move'
      using errcode = '23514';
  end if;

  -- A job nobody ever accepted cannot have incurred a cancellation fee.$new$);

select pg_temp.patch('public.job_payment_initiate(uuid,text,numeric,text,jsonb,uuid)',
$old$  if v_job.driver_id is null or not private.job_has_commission(p_job_id) then$old$,
$new$  if private.job_has_open_prompt(p_job_id) then
    raise exception 'a payment for this job is already waiting for approval on the phone'
      using errcode = '23514';
  end if;

  if v_job.driver_id is null or not private.job_has_commission(p_job_id) then$new$);

select pg_temp.patch('public.job_record_cash_payment(uuid)',
$old$  if exists (
    select 1 from public.payments p
     where p.job_id = p_job_id and p.payment_type = 'charge' and p.provider_status = 'pending'
  ) then$old$,
$new$  if private.job_has_open_prompt(p_job_id) then$new$);

select pg_temp.patch('public.payment_refund(uuid,numeric,text,text)',
$old$  select * into v_ledger
  from public.commission_ledger$old$,
$new$  -- The job stays paid by its first payment: nothing to take back.
  if private.is_duplicate_charge(v_original.job_id, p_payment_id) then
    insert into public.job_events (job_id, event_type, actor_id, details)
    values (
      v_original.job_id, 'note', coalesce(auth.uid(), v_original.customer_id),
      jsonb_build_object(
        'refund_payment_id', v_refund_payment,
        'original_payment_id', p_payment_id,
        'amount', p_refund_amount,
        'refund_type', p_refund_type,
        'status', 'processing',
        'duplicate_charge', true
      )
    );
    return v_refund_payment;
  end if;

  select * into v_ledger
  from public.commission_ledger$new$);

-- A duplicate charge's refund must not stop a failed refund being restored.
select pg_temp.patch('private.finish_refund_failure(uuid,text)',
$old$  where job_id = v_refund.job_id and id <> p_refund_id and status <> 'failed';$old$,
$new$  where job_id = v_refund.job_id and id <> p_refund_id and status <> 'failed'
    and not private.is_duplicate_charge(job_id, payment_id);$new$);
