# GetDueEra

**GetDueEra is a receivables and payment follow-up tool built by XKULTEK.**

A responsive marketing and authentication landing page for freelancers, agencies, consultants, and small businesses to learn about GetDueEra, explore planned packages, and create or log in to an account. The invoice-management workspace is not implemented yet.

## Included

- Orange-accented landing page with responsive layout and card effects
- Supabase email/password signup and login
- Free package information and paid plan cards marked as coming soon
- About, Contact, Terms, Privacy, and Refund/Cancellation pages
- Razorpay payment checkout is not currently enabled

## Deploy to Netlify

1. Connect this repository to Netlify and publish the repository root.
2. The Netlify function `netlify/functions/public-config.js` supplies the public Supabase project URL and publishable key using safe defaults; optional `SUPABASE_URL` and `SUPABASE_ANON_KEY` Netlify variables can override them. These are client-side credentials, not secret keys.
3. In Supabase Auth URL Configuration, set the Site URL to your production Netlify domain and allow the production domain for email confirmation and password-reset redirects.
4. Deploy the site. Check `/api/public-config` returns JSON containing `supabaseUrl` and `supabaseAnonKey` (the key is public by design).

The Supabase publishable/anon key is intended for browser use; it does not grant admin access by itself. Never put a Supabase secret/service-role key, Razorpay secret, or other private credentials in frontend code or this repository.

## Payment review

The public site describes GetDueEra, its Free and proposed paid plans, and its support contact. About, Contact, Terms, Privacy, and Refund/Cancellation pages are linked in the footer. Paid checkout is not currently enabled; the paid plan cards are previews and must not be treated as active offers.

Before submitting the website for payment-provider verification, the operator must confirm that `support@getdueera.com` is active and publish accurate legal/business details requested for the merchant profile, including the registered business name, address and phone/contact details. Do not publish invented details. Razorpay account activation and live-mode approval are separate from publishing these pages.

## Legal

Terms and Privacy are draft notices. Complete the operator details and review the documents for the actual service and jurisdiction before collecting real customer data.

## Brand

GetDueEra is built by [XKULTEK](https://xkultek.netlify.app/).
