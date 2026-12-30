# payment-initiate

Sends the mobile-money prompt for a delivered or completed job through Snippe.

- **Auth:** bearer JWT; only the job's customer.
- **Method:** `POST`. `X-Idempotency-Key` is required.
- **Body:** `{ job_id, phone, payment_method_id? }`. The amount comes from the job, never the app.
- **Response:** `201` with `{ payment_id, provider_code, order_reference, redirect_url, status }`.
  `redirect_url` is always null for mobile money.
- **Secrets:** `SNIPPE_API_KEY`.

While a prompt from the last ten minutes is still open, that one is returned instead of sending a
second, which could charge the customer twice. Only a clear refusal ends the attempt as failed; if
Snippe does not answer, it stays `pending`. The job becomes paid through `payment-webhook`,
`payment-status` or `scheduled-payment-reconcile`.
