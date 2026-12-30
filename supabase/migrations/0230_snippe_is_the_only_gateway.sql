-- 0230_snippe_is_the_only_gateway.sql
--
--   1. Every payment provider except Snippe is retired. One that past payments
--      point at stays, switched off, so the history keeps its provider.
--   2. Snippe has no refund API, and payment_refund refused such providers, so
--      nobody could be refunded. A refund is now always booked as 'processing';
--      staff send the money and mark it paid with the transfer reference.

-- Money not yet sent goes through Snippe.
update public.payouts p
   set payment_provider_id = s.id
  from public.payment_providers old
  join public.payment_providers s on s.country_id = old.country_id and s.code = 'snippe'
 where old.id = p.payment_provider_id and old.code <> 'snippe' and p.status = 'pending';

update public.fleets f
   set payout_provider_id = s.id
  from public.payment_providers old
  left join public.payment_providers s on s.country_id = old.country_id and s.code = 'snippe'
 where old.id = f.payout_provider_id and old.code <> 'snippe';

-- Saved methods hold tokens of the old gateways, which Snippe cannot use.
update public.payment_methods m
   set is_active = false, is_default = false
  from public.payment_providers old
 where old.id = m.provider_id and old.code <> 'snippe';

do $$
declare
  v_id uuid;
begin
  for v_id in select id from public.payment_providers where code <> 'snippe' loop
    begin
      delete from public.payment_providers where id = v_id;
    exception when foreign_key_violation then
      update public.payment_providers set is_active = false, is_default = false where id = v_id;
    end;
  end loop;
end $$;

alter table public.payment_providers
  add constraint payment_providers_only_snippe_active
  check (code = 'snippe' or not (is_active or is_default));

comment on constraint payment_providers_only_snippe_active on public.payment_providers is
  'The Edge Functions can only talk to Snippe.';

-- Changes the live function, which 0225 also patched.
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

select pg_temp.patch('public.payment_refund(uuid,numeric,text,text)',
$old$  if not v_provider.supports_refunds then
    raise exception 'provider % does not support refunds', v_provider.code
      using errcode = '23514';
  end if;

  if p_refund_amount < v_available and not v_provider.supports_partial_refunds then
    raise exception 'provider % does not support partial refunds', v_provider.code
      using errcode = '23514';
  end if;

$old$, '');
