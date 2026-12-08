# Payment-provider activation

SafeShift routes customer collections through exactly one **default** provider
per country. More than one provider may be configured and technically active,
but the mobile apps never choose a gateway and customers never see its name.

For Tanzania, the local and staging fixture deliberately uses **Snippe** as
the default. This is a commercial routing choice, not evidence that Snippe has
approved SafeShift's merchant account. Obtain written settlement, refund and
support terms before making that same choice in production. Selcom and
ClickPesa remain non-default options; ClickPesa's current adapter intentionally
exposes no refund API.

## Do not activate a provider until all of these are true

1. A legal SafeShift merchant account is approved and its settlement account,
   fees, payout limits, callback signing, refund process and support escalation
   contacts are documented.
2. The provider's sandbox or controlled production environment passes success,
   rejection, timeout, duplicate webhook, delayed webhook, incorrect amount,
   collection retry, payout, and reconciliation tests.
3. The required secrets are present in Supabase Vault or the Function secret
   store. For ClickPesa these are `CLICKPESA_CLIENT_ID`, `CLICKPESA_API_KEY`
   and `CLICKPESA_CHECKSUM_KEY`; do not put them in a Flutter build or Git.
4. `payment-webhook/clickpesa` is configured at the provider and a valid signed
   webhook reaches the intended environment. Test the checksum rejection path
   before accepting money.
5. Finance owns a daily reconciliation of provider settlement, `payments`,
   `wallet_topups`, refunds, payout batches and unresolved webhooks.

## Controlled activation

1. Deploy `payment-initiate`, `payment-webhook`, `wallet-topup-initiate`,
   `wallet-topup-status`, `payout-execute`, and `payment-refund` to staging.
2. Load the provider secrets into staging, register its staging callback, and
   execute the complete payment test matrix.
3. In production, create or update the Snippe provider row with the real
   secret reference. Set it active and default only after the checklist passes.
   The database permits one `is_default` provider per country.
4. Keep a second provider configured but not default. Promote it only through
   an incident/change record after its own callbacks and reconciliation pass.
5. Monitor `payment_webhooks`, `dead_letter_queue`, failed/pending payments,
   payout failures and provider response latency. Revert by removing the
   default/active provider from routing; do not change application code during
   a provider incident.

## Policy

- At launch, SafeShift supports a fixed quoted amount and payment after
  delivery: cash or a mobile-money prompt.
- Cash is recorded by the assigned driver only after collection; customers
  cannot mark a cash fare paid.
- Do not enable card payments, automatic fare adjustments, tips, multiple
  customer-visible gateways, or a provider fallback retry until reconciliation
  and customer-support procedures have been proven in staging.
