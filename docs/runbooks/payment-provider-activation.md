# Switching Snippe on

Snippe is the only payment gateway. It collects mobile money from customers,
loads wallets, and sends withdrawals and payouts. The apps never name it. It has
no refund API, so staff send refunds by hand. A database constraint stops any
other provider being switched on, because the functions cannot talk to one.

## Before real money

1. The SafeShift merchant account is approved, and its settlement account, fees,
   limits, refund procedure and support contacts are written down.
2. Success, refusal, timeout, repeated webhook, late webhook, wrong amount,
   withdrawal and payout have each been tried on staging.
3. Finance owns a daily comparison of Snippe's statement with `payments`,
   `wallet_topups`, `wallet_withdrawals`, `payouts` and `refunds`.

## Steps

1. Apply the migrations and deploy the functions together: the payout functions
   call database functions added in migration 0229.
2. Set the function secrets:

   ```bash
   npx --yes supabase secrets set --remote=<project-ref> \
     SNIPPE_API_KEY=<key> SNIPPE_WEBHOOK_SECRET=<secret> CRON_SECRET=<long-random-value>
   ```

3. Put the project URL and the **same** `CRON_SECRET` in Vault, so the database can
   start the automatic recheck. Copy `supabase/scripts/setup-vault-secrets.sh.example`
   as its header explains and run it with `DB_URL` set to this project.
4. In Snippe, enter the webhook URL
   `https://<project-ref>.supabase.co/functions/v1/payment-webhook/snippe`.
5. In the console, open **Payments → Payment providers** and turn Snippe on.
6. Pay one small job, load one wallet, withdraw once, and pay one payout. Each must
   finish without staff help.
7. Remove the functions of retired gateways if this project ever had them:

   ```bash
   for name in payment-selcom-initiate payment-selcom-webhook \
     payment-flutterwave-initiate payment-flutterwave-webhook; do
     npx --yes supabase functions delete "$name" --remote=<project-ref>
   done
   ```

## Every day

- **Payments → Needs attention:** customers charged twice, and Snippe events that
  could not be applied.
- **Payouts → Needs attention:** payouts Snippe has not confirmed after 30 minutes,
  and withdrawals waiting for staff. Look the reference up in Snippe before
  answering: calling a delivered payout failed lets it be paid twice.
- **Refunds:** open the payment, issue the refund, send the money, then mark it as
  paid with the transfer reference.
- To stop taking mobile money during an incident, turn Snippe off. Cash still works.

## Policy

- The fare is the fixed quoted amount, paid after delivery in cash or by mobile
  money.
- The assigned driver records cash after collecting it; customers cannot.
