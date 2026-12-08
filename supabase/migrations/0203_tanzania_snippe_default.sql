-- ==========================================================================
-- Tanzania's preferred mobile-money gateway is Snippe.
--
-- This migration deliberately does not activate the provider: activation
-- requires SNIPPE_API_KEY and SNIPPE_WEBHOOK_SECRET to be present in the
-- Edge Function secrets and a verified webhook endpoint. Until then, any
-- already-active provider remains the collection fallback.
-- ==========================================================================

update public.payment_providers
   set is_default = false
 where country_id = (select id from public.countries where iso_code = 'TZ');

insert into public.payment_providers (
  country_id,
  code,
  name,
  provider_type,
  webhook_secret_reference,
  supports_refunds,
  supports_partial_refunds,
  supports_payouts,
  supports_collections,
  config,
  is_active,
  is_default
)
select
  c.id,
  'snippe',
  'Snippe',
  'mobile_money_aggregator',
  'SNIPPE_WEBHOOK_SECRET',
  false,
  false,
  true,
  true,
  '{"settlement":"confirm with merchant contract","methods":["mpesa","tigopesa","airtelmoney","halopesa"]}'::jsonb,
  false,
  true
from public.countries c
where c.iso_code = 'TZ'
on conflict (country_id, code) do update
  set name = excluded.name,
      provider_type = excluded.provider_type,
      webhook_secret_reference = excluded.webhook_secret_reference,
      supports_refunds = excluded.supports_refunds,
      supports_partial_refunds = excluded.supports_partial_refunds,
      supports_payouts = excluded.supports_payouts,
      supports_collections = excluded.supports_collections,
      config = excluded.config,
      is_default = true;
