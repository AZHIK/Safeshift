# payment-status

Tells the customer app whether a job is paid and how the latest attempt is going.

- **Auth:** bearer JWT; only the job's customer.
- **Method:** `POST`.
- **Body:** `{ job_id }`.
- **Response:** `{ job_id, payment_status, attempt_status }`. `attempt_status` is null when the job is
  paid or was never attempted.
- **Secrets:** `SNIPPE_API_KEY`.

An attempt older than 15 seconds is checked with Snippe, so a lost webhook does not leave a paid job
unpaid.
