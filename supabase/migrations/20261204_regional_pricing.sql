-- Regional pricing: INR for India, USD for the United States, EUR for Europe.
-- Existing amount_paise values are retained as the payment provider's smallest currency unit
-- (paise for INR, cents for USD/EUR) for compatibility with the current payment ledger.
alter table public.razorpay_orders
  drop constraint if exists razorpay_orders_currency_check;
alter table public.razorpay_orders
  add constraint razorpay_orders_currency_check
  check (currency in ('INR', 'USD', 'EUR'));
