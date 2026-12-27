-- 0222_mobile_money_payment_method.sql
--
-- Snippe collects from any Tanzanian mobile-money network using only the
-- customer's phone number, so the app no longer asks which network. New jobs
-- record the generic 'mobile_money' method; the per-network values stay for
-- jobs booked before this change.

alter type public.payment_method add value if not exists 'mobile_money';

comment on type public.payment_method is
  'Customer payment method. mobile_money: any Tanzanian network, collected by phone number. mpesa, tigopesa, airtelmoney and halopesa are kept for older jobs.';
