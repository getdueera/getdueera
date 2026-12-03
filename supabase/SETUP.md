# GetDueEra workspace setup

This repository contains the static GetDueEra site and Supabase-backed workspace. The latest product changes are being prepared in a pull request; merge them to `main` only after reviewing and completing the setup below.

## 1. Database schema

For a new project:
1. Open Supabase project `akiehcasvyexukxkyqgf` → **SQL Editor**.
2. Run the complete `supabase/schema.sql`.
3. Confirm `profiles`, `clients`, `invoices`, `invoice_payments`, `activity_events`, and `recurring_invoice_templates` exist.

For the existing project where the original schema has already been run:
1. Run `supabase/migrations/20261202_product_completion.sql` once in the SQL Editor.
2. Run `supabase/migrations/20261203090000_grant_reminder_email_table_access.sql` once in the SQL Editor. It grants the reminder Edge Function its required server-side table permissions.
3. Verify `activity_events` and `recurring_invoice_templates` exist and RLS is enabled.
4. Verify the scheduled job named `getdueera-recurring-invoices` exists in Supabase Cron.

The migration adds an account-scoped activity timeline and recurring invoice schedules. Recurring invoices are generated daily at 02:15 UTC (07:45 India time); missed periods are caught up, and a schedule pauses if generation fails so you can review it. Do not run the migration repeatedly unless you understand its idempotent cron behavior.

## 2. Email reminders (Resend)

The dashboard includes a **Send email reminder** action. It uses the authenticated `supabase/functions/send-reminder` Edge Function and Resend; it does not expose provider secrets in the browser.

Before sending real email:
1. Create/verify a sender domain with Resend. Resend generally requires a verified domain; a personal Gmail address is not a verified sending domain.
2. Set these Edge Function secrets in Supabase (never commit values):
   - `RESEND_API_KEY`
   - `RESEND_FROM_EMAIL` (for example, `GetDueEra <reminders@your-verified-domain>`)
3. Deploy the function:
   ```bash
   supabase functions deploy send-reminder --project-ref akiehcasvyexukxkyqgf
   supabase secrets set RESEND_API_KEY=YOUR_RESEND_KEY RESEND_FROM_EMAIL="GetDueEra <reminders@your-verified-domain>" --project-ref akiehcasvyexukxkyqgf
   ```
4. Test with a client email you control first.
5. Deploy the scheduled function and enable daily delivery:
   ```bash
   supabase functions deploy send-scheduled-reminders --project-ref akiehcasvyexukxkyqgf
   ```
   Then review and run `supabase/enable-reminder-cron.sql` once. It stores the project URL and service-role JWT in Supabase Vault and schedules the daily job. Replace the placeholder only in the SQL Editor; never commit the real key. The dashboard's Account → Automatic email reminders toggle is opt-in per user.

The configured sender's replies are directed to the official support address `getdueera.xkultek@gmail.com`. Do not use your Gmail support address as the Resend sender unless the provider verifies it.

## 3. Auth configuration

In **Authentication → URL Configuration**:
- Set the Site URL to the final production domain.
- Add `https://getdueera.vercel.app/**` and your final custom domain's auth callback URL to allowed redirect URLs.
- Keep email confirmation enabled for production and configure reliable SMTP delivery in **Authentication → SMTP Settings**.

In **Authentication → Security and Protection**, enable leaked-password protection.

## 4. Deploy to Vercel

1. Review and merge the product-completion pull request into `main`.
2. Confirm Vercel deploys the `main` branch from repository root, with no build command and root output.
3. Confirm deployment succeeds and security headers are applied.
4. Test signup, login, logout and password recovery.
5. Create a client, invoice, partial payment and final payment.
6. Check invoice PDF print/save, activity timeline, recurring template creation and scheduled invoice generation.
7. Send a reminder to an email you control after the Resend function is deployed and configured.
8. Test with a second account to verify RLS isolation.

## Razorpay checkout\n\nFollow [Razorpay checkout setup](RAZORPAY_SETUP.md) to add the API Key ID, API Key Secret and webhook secret to Supabase Edge Function Secrets, register the signed webhook, and test the 30-day plan purchase. The payment database migration and three Edge Functions have been deployed to the connected Supabase project.\n\n## Current functional boundaries

- Invoice PDF is a print-ready payment tracking document; it is not a GST-compliant tax invoice.
- Recurring templates automatically generate invoice records through Supabase Cron after the migration is applied. Review generated invoices before sending them to customers.
- Reminder email delivery requires a deployed Edge Function, Resend API key and verified sender domain.
- Paid plan access is activated only by the server-side Razorpay verification function or signed webhook. Never set a user's plan manually from frontend code.
- Dashboard totals are not currency-converted. Avoid mixing currencies when interpreting totals.
