-- Staff who run payouts (view_payouts / manage_payouts) can see driver wallet
-- withdrawals and resolve one whose outcome the gateway never reported.

drop policy if exists wallet_withdrawals_select_own_or_staff on public.wallet_withdrawals;
create policy wallet_withdrawals_select_own_or_staff
  on public.wallet_withdrawals for select to authenticated
  using (
    profile_id = (select auth.uid())
    or created_by = (select auth.uid())
    or (select public.has_permission('view_all_wallets'))
    or (select public.has_permission('view_payouts'))
  );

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
  if not (private.is_service_context()
          or public.has_permission('manage_payments')
          or public.has_permission('manage_payouts')) then
    raise exception 'manage_payouts permission required' using errcode = '42501';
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
