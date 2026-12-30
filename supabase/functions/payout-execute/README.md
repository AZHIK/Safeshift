# payout-execute

Sends one staff payout to a driver or fleet through Snippe.

- **Auth:** `process_payouts` permission.
- **Method:** `POST`. `X-Idempotency-Key` is required.
- **Body:** `{ payout_id }`.
- **Response:** `{ payout_id, status, provider_reference }`.
- **Secrets:** `SNIPPE_API_KEY`.

`payout_claim` moves a pending payout to `processing`, so two requests can never send it twice. It
becomes `completed`, and the wallet is debited, only when Snippe confirms delivery. A clear refusal
marks it failed. If Snippe does not answer it stays `processing`; after 30 minutes it appears under
"Needs attention" on the Payouts page.
