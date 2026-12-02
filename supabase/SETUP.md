# GetDueEra workspace setup (prepared, not deployed)

The workspace is on the `feature/receivables-workspace` branch. The branch includes Vercel-compatible security headers, but it has not been merged or deployed to the live Vercel project.

## 1. Install the database schema

1. Open the Supabase project `akiehcasvyexukxkyqgf`.
2. Go to **SQL Editor** and create a new query.
3. Paste the complete contents of `supabase/schema.sql` and run it.
4. Verify the `profiles`, `clients`, `invoices`, and `invoice_payments` tables exist in the `public` schema.
5. In **Project Settings → API / Data API**, confirm the tables are exposed to the Data API. The SQL grants access only to the authenticated role and enables RLS on every table.

This script creates the schema, owner-scoped RLS policies, an account profile trigger plus backfill, Free-plan limits, and an atomic payment-recording function. It does not create sample customer or invoice data.

## 2. Auth configuration

In **Authentication → URL Configuration**:
- Set the Site URL to the final production domain.
- Add `https://getdueera.vercel.app/**` and your final custom domain's auth callback URL to the allowed redirect URLs (keep localhost only if you use it for development).
- Keep email confirmation enabled unless you intentionally choose otherwise.

In **Authentication → Security and Protection**, enable leaked-password protection. Supabase currently reports this setting as disabled.

## 3. Publish the workspace on Vercel

1. Review and merge this branch into `main` only after the schema is installed and reviewed.
2. In Vercel, confirm the project deploys the `main` branch from the repository root, with no build command and the root as the output directory for this plain static site.
3. Confirm the Vercel deployment succeeds and that `vercel.json` security headers are applied.
4. Sign in with an existing account; the SQL backfills its profile.
5. Create a client, create an invoice, record a partial payment, and confirm the balance/status updates.
6. Test RLS using a second account to confirm it cannot see the first account's data.

## Current functional boundaries

- Invoice records track invoices already sent elsewhere. GetDueEra does not generate GST-compliant tax invoices.
- Payment entry records payments received from customers; it is not a payment gateway.
- Reminder buttons open a prefilled email in the user's mail application. Email is not sent automatically.
- Paid package checkout and entitlement activation remain disabled. Do not grant paid plans manually from browser code. A future Razorpay integration must verify payment server-side and update `profiles.plan` / `plan_expires_at` through a trusted server function or webhook.
- Dashboard totals are not currency-converted. Avoid mixing currencies when interpreting totals.
