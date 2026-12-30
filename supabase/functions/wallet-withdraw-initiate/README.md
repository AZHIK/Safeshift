# wallet-withdraw-initiate

Withdraws from a driver's wallet, or a fleet owner's when `fleet_id` is given, to mobile money.

- **Auth:** bearer JWT; `wallet_withdrawal_create` checks the rules and holds the amount.
- **Method:** `POST`. `X-Idempotency-Key` is required.
- **Body:** `{ amount, phone, fleet_id? }`, a whole amount from 5,000 (Snippe's minimum) to 5,000,000.
- **Response:** `201` with `{ withdrawal_id, order_reference, provider_code, amount, currency_code, status }`.
- **Secrets:** `SNIPPE_API_KEY`.

A refused transfer returns the money to the wallet at once. If Snippe does not answer, the transfer may
have left: the money stays held and staff resolve it on the console's Payouts page.
