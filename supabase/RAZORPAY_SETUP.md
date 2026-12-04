# Razorpay checkout setup (GetDueEra)

Razorpay checkout has been integrated using Supabase Edge Functions. The frontend never receives the Razorpay Key Secret. Plan prices and currencies are fixed server-side by the selected pricing region. INR orders use paise; USD and EUR orders use cents. Each purchase is a **one-time 30-day access period**, not an auto-renewing subscription.

## 1. Add the three keys to Supabase (not Vercel)

Open the Supabase Dashboard for project `akiehcasvyexukxkyqgf`:

**Project Settings → Edge Functions → Secrets** (or **Edge Functions → Secrets**, depending on the dashboard layout).

Add these exact names:

| Name | Value |
|---|---|
| `RAZORPAY_KEY_ID` | Your Razorpay API Key ID (for Live mode, starts with `rzp_live_`) |
| `RAZORPAY_KEY_SECRET` | The matching Razorpay API Key Secret |
| `RAZORPAY_WEBHOOK_SECRET` | A new, private webhook secret you choose and enter again when creating the webhook |

Click **Save**. Supabase Edge Functions read these secrets at runtime; no redeploy is needed after adding or changing them.

Get the API Key ID and Secret from Razorpay Dashboard → **Account & Settings → API Keys**. Generate Live keys only after your Razorpay account is activated for live payments. Razorpay shows the secret when it is generated; store it securely.

**Never** paste the Key Secret or webhook secret into ChatGPT, website HTML/JavaScript, GitHub, or Vercel's public/browser environment variables. Do not share screenshots that reveal either secret. If a secret has been exposed, rotate it in Razorpay and update the Supabase secret.

## 2. Register the Razorpay webhook

In Razorpay Dashboard → **Account & Settings → Webhooks** (or the Webhooks section):

- Webhook URL: `https://akiehcasvyexukxkyqgf.supabase.co/functions/v1/razorpay-webhook`
- Secret: enter the exact value you stored as `RAZORPAY_WEBHOOK_SECRET`
- Subscribe to: `payment.captured` and `payment.failed`
- Save the webhook and use Razorpay's **Test Webhook** action if available.

The webhook validates Razorpay's HMAC signature against the original raw request body. Do not use the API Key Secret as the webhook secret.

## 3. Confirm plan prices

Server-side plan mapping (cannot be changed by the browser):

- Starter: ₹499 for 30 days (49,900 paise)
- Pro: ₹999 for 30 days (99,900 paise)
- Business: ₹1,999 for 30 days (199,900 paise)

A verified, captured payment activates the selected plan. If the payment is already captured but the browser verification callback fails, the webhook can still activate it. Do not ask the customer to pay again while confirmation is pending.

## 4. Verify live readiness

After saving secrets and the webhook:

1. Sign in to GetDueEra using an account you control.
2. Click **Buy Starter** and complete a real ₹499 purchase using a payment method you control.
3. Confirm Razorpay shows the payment as **Captured**.
4. Confirm the GetDueEra workspace shows **Starter** and an expiry date about 30 days from purchase.
5. Check Supabase Table Editor → `razorpay_orders`: the matching order should be `paid` and contain the payment ID.
6. Test one failed/abandoned checkout and confirm no paid plan is activated.

Razorpay processing fees and any applicable taxes are charged according to your Razorpay account terms. Make sure the merchant profile, support contact, Terms, Privacy and Refund policy are accurate before accepting public payments.

## Endpoints deployed

- `create-razorpay-order` — authenticated; creates a server-priced order.
- `verify-razorpay-payment` — authenticated; verifies the checkout signature, checks the payment with Razorpay, captures an authorized payment if needed, and activates the plan.
- `razorpay-webhook` — public webhook endpoint; accepts only valid signed events and processes activation idempotently.

The database migration `20261203_razorpay_payments.sql` creates the payment ledger, RLS policy, and a server-only atomic activation function. Apply the new migration `20261204_regional_pricing.sql` to allow USD and EUR orders before enabling the regional checkout in production. Authenticated users can read their own order records but cannot insert or alter payment or plan activation data.
