# promo-campaign-send

Announces an active promotion to the customers who can use it.

- **Auth:** `send_notification` permission.
- **Method:** `POST`.
- **Body:** `{ promo_id, channels? }`, any of `push` and `sms`; `push` by default.
- **Response:** `{ promo_id, channels, scanned, eligible, queued, sent, skipped, failed, remaining }`.
- **Secrets:** `FCM_SERVICE_ACCOUNT_JSON` for push, `MESEJI_API_KEY` for SMS.

It looks at up to 1,000 customers per call. `remaining` counts those it did not reach; calling again
starts from the same customers, so it does not continue to them. Opted-out customers are skipped.
