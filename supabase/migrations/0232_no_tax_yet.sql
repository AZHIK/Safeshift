-- 0232_no_tax_yet.sql
--
-- Tax is out of this phase; it returns after testing and the LATRA integration.
--
--   1. No VAT on fares and no withholding on driver payouts.
--   2. Tax rates, their functions and their permission are gone.
--   3. The columns stay for that later work, held at zero by the *_no_tax_yet
--      constraints. Bringing tax back starts with dropping those.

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

select pg_temp.patch('public.job_pay_complete(uuid,text,text)', $old$      'withholding_tax_amount', v_tax,
$old$, '');
select pg_temp.patch('public.job_pay_complete(uuid,text,text)', $old$  v_tax := public.apply_withholding_tax(v_job.id);
$old$, '');
select pg_temp.patch('public.job_pay_complete(uuid,text,text)', $old$  v_tax     numeric(14,2);
$old$, '');

select pg_temp.patch('public.job_pay(uuid,uuid,uuid,text,text)', $old$v_ledger.commission_amount,
      'withholding_tax_amount', v_tax
$old$, $new$v_ledger.commission_amount
$new$);
select pg_temp.patch('public.job_pay(uuid,uuid,uuid,text,text)', $old$  v_tax := public.apply_withholding_tax(p_job_id);
$old$, '');
select pg_temp.patch('public.job_pay(uuid,uuid,uuid,text,text)', $old$  v_tax      numeric(14,2);
$old$, '');

select pg_temp.patch('public.admin_config_reference_counts(text,uuid)', $old$      'tax_rates',         (select count(*) from public.tax_rates where country_id = p_id and is_active),
$old$, '');

select pg_temp.patch('private.write_pricing_version_rows(uuid,jsonb)',
  $old$coalesce((v_rates ->> 'vat_rate')::numeric, 0.18)$old$, '0');

-- The new plan function loses its VAT argument, so it is created beside the old one.
do $$
declare
  v_old regprocedure := 'public.admin_create_pricing_plan(uuid,uuid,uuid,text,text,text,uuid,character,numeric,numeric,numeric,numeric,numeric)';
  v_def text := pg_get_functiondef(v_old);
begin
  v_def := replace(v_def, ', p_vat_rate numeric DEFAULT 0.18', '');
  v_def := replace(v_def, 'minimum_charge, vat_rate', 'minimum_charge');
  v_def := replace(v_def, 'p_minimum_charge, p_vat_rate', 'p_minimum_charge');
  if v_def ~ 'vat_rate' then
    raise exception 'admin_create_pricing_plan still mentions VAT';
  end if;
  execute format('drop function %s', v_old);
  execute v_def;
end $$;
revoke all on function public.admin_create_pricing_plan(uuid,uuid,uuid,text,text,text,uuid,character,numeric,numeric,numeric,numeric) from public, anon;
grant execute on function public.admin_create_pricing_plan(uuid,uuid,uuid,text,text,text,uuid,character,numeric,numeric,numeric,numeric) to authenticated, service_role;

drop function public.apply_withholding_tax(uuid);
drop function public.resolve_tax_rate(uuid, text, text, timestamptz);
drop table public.tax_rates;
delete from public.admin_permissions_catalog where permission_key = 'manage_taxes';

update public.pricing_plan_base_rates set vat_rate = 0 where vat_rate <> 0;
alter table public.pricing_plan_base_rates
  alter column vat_rate set default 0,
  add constraint pricing_plan_base_rates_no_tax_yet check (vat_rate = 0);
alter table public.quotes add constraint quotes_no_tax_yet check (vat = 0);
alter table public.invoices add constraint invoices_no_tax_yet check (tax_amount = 0);
alter table public.payouts add constraint payouts_no_tax_yet check (withholding_tax = 0);
alter table public.commission_ledger
  add constraint commission_ledger_no_tax_yet check (withholding_tax_amount = 0);
