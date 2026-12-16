-- Customer-visible promotions and templates used by the campaign dispatcher.

create or replace function public.customer_available_promos()
returns table (
  id uuid,
  code text,
  name text,
  description text,
  discount_type text,
  discount_value numeric,
  max_discount_amount numeric,
  min_purchase_amount numeric,
  currency_code char(3),
  valid_to timestamptz,
  requires_quote_check boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select pc.id, pc.code, pc.name, pc.description, pc.discount_type,
         pc.discount_value, pc.max_discount_amount, pc.min_purchase_amount,
         pc.currency_code, pc.valid_to,
         exists (
           select 1 from public.promo_code_eligibility_rules r
            where r.promo_code_id = pc.id and r.rule_type = 'specific_zone'
         )
    from public.promo_codes pc
   where auth.uid() is not null
     and public.promo_code_valid(pc.id, auth.uid(), now())
     and not exists (
       select 1 from public.promo_code_eligibility_rules r
        where r.promo_code_id = pc.id
          and (
            (r.rule_type = 'first_job' and exists (
              select 1 from public.jobs j where j.customer_id = auth.uid()
            ))
            or (r.rule_type = 'min_jobs_completed' and (
              select count(*) from public.jobs j
               where j.customer_id = auth.uid() and j.status = 'completed'
            ) < coalesce((r.rule_value ->> 'min_jobs')::integer, 0))
            or (r.rule_type = 'min_account_age_days' and not exists (
              select 1 from public.profiles p
               where p.id = auth.uid()
                 and p.created_at <= now() - make_interval(days => coalesce((r.rule_value ->> 'min_days')::integer, 0))
            ))
            or (r.rule_type = 'specific_day_of_week' and extract(
              dow from (now() at time zone coalesce((
                select c.default_timezone from public.profiles p
                left join public.countries c on c.id = p.default_country_id
                where p.id = auth.uid()
              ), 'Africa/Dar_es_Salaam'))
            )::integer <> coalesce((r.rule_value ->> 'day_of_week')::integer, -1))
          )
     )
   order by pc.valid_to asc, pc.created_at desc;
$$;

comment on function public.customer_available_promos() is
  'Returns promos currently eligible for the signed-in customer. Zone and cart constraints remain authoritatively checked at quote time.';

revoke all on function public.customer_available_promos() from public, anon;
grant execute on function public.customer_available_promos() to authenticated;

-- Global fallbacks mean promotion campaigns work in every operating country;
-- country/language-specific templates can still override these from Settings.
insert into public.notification_templates (
  country_id, language_id, code, channel, title_template, body_template,
  variables, deep_link_template, is_active
)
select null, l.id, 'promo_campaign', 'push',
       case when l.code = 'sw' then 'Ofa mpya ya SafeShift' else 'A new SafeShift offer' end,
       case when l.code = 'sw'
         then 'Tumia {promo_code} kwa {promo_name}. {promo_description}'
         else 'Use {promo_code} for {promo_name}. {promo_description}'
       end,
       array['promo_code','promo_name','promo_description'],
       'safeshift://promotions', true
  from public.languages l
 where l.code in ('en', 'sw')
on conflict (country_id, language_id, code, channel) do nothing;

insert into public.notification_templates (
  country_id, language_id, code, channel, title_template, body_template,
  variables, deep_link_template, is_active
)
select null, l.id, 'promo_campaign', 'sms', null,
       case when l.code = 'sw'
         then 'SafeShift: Tumia {promo_code} kwa {promo_name}. {promo_description}'
         else 'SafeShift: Use {promo_code} for {promo_name}. {promo_description}'
       end,
       array['promo_code','promo_name','promo_description'], null, true
  from public.languages l
 where l.code in ('en', 'sw')
on conflict (country_id, language_id, code, channel) do nothing;
