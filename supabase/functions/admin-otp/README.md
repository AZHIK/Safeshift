# admin-otp

Sends the email or SMS code for the console's second sign-in step.

- **Auth:** bearer JWT of a signed-in console session.
- **Method:** `POST`.
- **Body:** `{ channel: "email" | "sms" }`, `email` by default.
- **Response:** `{ sent, channel, to, expires_in_seconds }`, with the address masked.
- **Secrets:** `BREVO_API_KEY` and `BREVO_SENDER` for email; `MESEJI_API_KEY` and `MESEJI_SENDER_ID`
  for SMS.

The code never reaches the browser. One code a minute; more get `429`. A code that could not be sent is
discarded. The console offers these channels only when `CONSOLE_2FA_METHODS` lists them.
