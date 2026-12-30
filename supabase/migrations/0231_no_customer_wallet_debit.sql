-- 0231_no_customer_wallet_debit.sql
--
-- A customer who paid a fare by mobile money was also debited in their wallet,
-- which that money never entered. The balance went negative, a driver or fleet
-- owner booking on the same account lost real earnings, and a frozen wallet
-- made a payment the gateway had already taken fail.
--
--   1. A captured payment no longer touches the customer's wallet.
--   2. Every such debit is returned with one correcting entry per job. The
--      ledger is append-only, so the old entries stay.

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

select pg_temp.patch('public.job_pay_complete(uuid,text,text)',
$old$  perform private.wallet_post(
    v_job.customer_id, -v_payment.amount, v_payment.currency_code,
    'payment', 'job', v_job.id, 'Customer payment for job', false, true
  );

$old$, '');

select pg_temp.patch('public.job_pay(uuid,uuid,uuid,text,text)',
$old$  perform private.wallet_post(
    v_job.customer_id, -v_quote.total, v_quote.currency_code,
    'payment', 'job', p_job_id, 'Customer payment for job', false, true
  );

$old$, '');

do $$
declare
  v_row record;
begin
  for v_row in
    select w.profile_id, t.currency_code, t.reference_id, -sum(t.amount) as amount
      from public.wallet_transactions t
      join public.wallets w on w.id = t.wallet_id
     where t.transaction_type = 'payment'
       and t.reference_type = 'job'
       and t.description = 'Customer payment for job'
       and t.amount < 0
     group by w.profile_id, t.currency_code, t.reference_id
  loop
    perform private.wallet_post(
      v_row.profile_id, v_row.amount, v_row.currency_code,
      'adjustment', 'job', v_row.reference_id,
      'Correction: this fare was paid by mobile money'
    );
  end loop;
end $$;
