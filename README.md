# GetDueEra

**GetDueEra is a receivables and payment follow-up tool built by XKULTEK.**

A responsive marketing site and receivables workspace for freelancers, agencies, consultants, and small businesses. The workspace supports client records, invoice balances and due dates, payment logging, collection priorities, print-ready invoice statements, recurring invoice templates, activity history, and email reminders through a configured Edge Function.

## Included

- Orange-accented landing page with responsive layout and card effects
- Supabase email/password signup and login
- Free package information and paid plan cards marked as coming soon
- About, Contact, Terms, Privacy, and Refund/Cancellation pages
- Client and invoice workspace (see `dashboard.html`)
- Payment history and atomic payment recording
- CSV export for invoices and payment records
- Email reminder sending through a secured Supabase Edge Function + Resend (requires verified sender and secrets); mail-app drafts remain available
- Print-ready invoice PDF workflow via browser print/save as PDF
- Recurring invoice templates with daily scheduled generation after the product migration
- Account-scoped invoice and payment activity timeline
- In-workspace plan comparison and legal/support links
- User-owned Supabase tables with row-level security and database-enforced Free limits
- Setup SQL and launch checklist in `supabase/schema.sql` and `supabase/SETUP.md`
- Razorpay payment checkout is not currently enabled

## Deploy to Vercel

1. Connect this repository to Vercel and deploy the repository root.
2. The landing page initializes Supabase Auth directly with the project's public publishable key; sign-in no longer depends on a Netlify function or environment-variable endpoint.
3. In Supabase Auth URL Configuration, set the Site URL to your production Vercel domain and allow the production domain for email confirmation and password-reset redirects. Signup explicitly returns confirmation links to the current site origin.
4. Deploy the site. The site is static HTML/JavaScript and needs no build command.

The Supabase publishable/anon key is intended for browser use; it does not grant admin access by itself. Never put a Supabase secret/service-role key, Razorpay secret, or other private credentials in frontend code or this repository.

## Workspace setup

Follow [supabase/SETUP.md](supabase/SETUP.md) to install the schema, verify RLS, configure auth redirects, and test the workspace before deployment.

## Payment review

The public site describes GetDueEra, its Free and proposed paid plans, and its support contact. About, Contact, Terms, Privacy, and Refund/Cancellation pages are linked in the footer. Paid checkout is not currently enabled; the paid plan cards are previews and must not be treated as active offers. Payment entry in the workspace is a record of money received, not a customer-facing checkout. Apply the product-completion migration and configure the reminder Edge Function as documented in `supabase/SETUP.md`.

Before submitting the website for payment-provider verification, the operator must confirm that `getdueera.xkultek@gmail.com` is active and publish accurate legal/business details requested for the merchant profile, including the registered business name, address and phone/contact details. Do not publish invented details. Razorpay account activation and live-mode approval are separate from publishing these pages.

## Legal

Terms and Privacy are draft notices. Complete the operator details and review the documents for the actual service and jurisdiction before collecting real customer data.

## Brand

GetDueEra is built by [XKULTEK](https://xkultek.netlify.app/).
