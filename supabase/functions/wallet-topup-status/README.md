# wallet-topup-status

Tells the app how a wallet top-up is going.

- **Auth:** bearer JWT; whoever made the top-up, or the wallet's owner.
- **Method:** `POST`.
- **Body:** `{ topup_id }`.
- **Response:** `{ topup_id, status, amount, currency_code, failure_reason }`.
- **Secrets:** `SNIPPE_API_KEY`.

A top-up pending for more than 20 seconds is checked with Snippe and finished if there is an answer.
