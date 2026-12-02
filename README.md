# GetDueEra

**GetDueEra is a receivables and payment follow-up tool built by XKULTEK.**

A responsive marketing site for freelancers, agencies, consultants, and small businesses to learn about GetDueEra, explore planned packages, and create or log in to an account.

## Included

- Orange-accented landing page with responsive layout and card effects
- Supabase email/password signup and login
- Free package information and paid plan cards marked as coming soon
- About, Terms, and Privacy pages
- Razorpay and payment checkout are intentionally not included in this release

## Deploy to Netlify

1. Connect this repository to Netlify and publish the repository root.
2. Add `SUPABASE_URL` and `SUPABASE_ANON_KEY` in Netlify environment variables.
3. In Supabase Auth settings, set the Site URL to your Netlify domain and add the domain to allowed redirect URLs.
4. Deploy the site.

The Supabase anon key is intended for browser use with Supabase Row Level Security. Never put a Supabase service-role key, Razorpay secret, or other private credentials in frontend code or this repository.

## Payments

Paid checkout and Razorpay integration are not enabled. Paid plan buttons show a coming-soon message. Payment integration will be added later.

## Legal

Terms and Privacy are draft notices. Complete the operator details and review the documents for the actual service and jurisdiction before collecting real customer data.

## Brand

GetDueEra is built by [XKULTEK](https://xkultek.netlify.app/).
