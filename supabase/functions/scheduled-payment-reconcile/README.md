# scheduled-payment-reconcile

Finishes payments, top-ups, withdrawals and payouts whose webhook was lost.

- **Auth:** `X-Cron-Secret` matching `CRON_SECRET`.
- **Method:** `POST`, no body needed.
- **Response:** `{ checked, finished, still_open, errors, out_of_time? }`.
- **Secrets:** `CRON_SECRET`, `SNIPPE_API_KEY`.

`pg_cron` calls it every two minutes when something from the last seven days is open. It needs
`safeshift_project_url` and `CRON_SECRET` in Vault. A collection nobody approved is given up after a
day. Money going out is never given up: without an answer it stays open for staff. A request Snippe
never acknowledged has no reference to ask about, so it also waits for its webhook or for staff.
