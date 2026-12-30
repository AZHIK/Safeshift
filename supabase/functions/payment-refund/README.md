# payment-refund

Records a full or partial refund. **It sends no money:** Snippe has no refund API.

- **Auth:** `process_refunds` permission.
- **Method:** `POST`. `X-Idempotency-Key` is required.
- **Body:** `{ payment_id, amount, reason, refund_type? }`.
- **Response:** `201` with `{ refund_id, refund_payment_id, status: "processing" }`.

`payment_refund` checks the amount left to refund and takes the driver's share and the commission back
in proportion. A duplicate charge takes nothing back. Staff then send the money and, on the payment's
page in the console, mark the refund as paid with the transfer reference, or cancel it, which returns
what was taken back.
