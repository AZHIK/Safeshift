# wallet-topup-initiate

Sends a mobile-money prompt that loads a driver's wallet, or a fleet owner's when `fleet_id` is given.

- **Auth:** bearer JWT; `wallet_topup_create` checks who may top up which wallet.
- **Method:** `POST`. `X-Idempotency-Key` is required.
- **Body:** `{ amount, phone, fleet_id? }`, a whole amount from 1,000 to 5,000,000.
- **Response:** `201` with `{ topup_id, provider_code, order_reference, status }`.
- **Secrets:** `SNIPPE_API_KEY`.

The wallet is credited when Snippe confirms. If Snippe does not answer, the top-up stays `pending`; a
clear refusal ends it as failed.
