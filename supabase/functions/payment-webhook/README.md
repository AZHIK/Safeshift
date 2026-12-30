# payment-webhook

Where Snippe reports job payments, wallet top-ups, withdrawals and staff payouts:
`/functions/v1/payment-webhook/snippe`.

- **Auth:** Snippe's signature over the timestamp and raw body. A missing, wrong or old signature gets
  `401`; any other gateway name gets `422`.
- **Method:** `POST`.
- **Secrets:** `SNIPPE_WEBHOOK_SECRET`, `SNIPPE_API_KEY`.
- **Idempotency:** `record_payment_webhook` stores each event once; a repeat returns
  `{ duplicate: true }`.

A reported success is confirmed with Snippe before any money is credited; if Snippe has not confirmed
it yet the answer is `502`, so the event is delivered again. A payment smaller than expected is held
for review. A failed withdrawal returns the held money to the wallet. A payout debits the wallet only
on success. Events that could not be applied appear on the console's Payments page.
