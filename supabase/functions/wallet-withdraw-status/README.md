# wallet-withdraw-status

Tells the app how a withdrawal is going.

- **Auth:** bearer JWT; whoever made the withdrawal, or the wallet's owner.
- **Method:** `POST`.
- **Body:** `{ withdrawal_id }`.
- **Response:** `{ withdrawal_id, status, amount, currency_code, failure_reason }`.
- **Secrets:** `SNIPPE_API_KEY`.

One that Snippe accepted more than 20 seconds ago is checked there and finished if there is an answer.
