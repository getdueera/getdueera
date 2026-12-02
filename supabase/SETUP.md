# GetDueEra workspace setup (prepared, not deployed)

The workspace is on the `feature/receivables-workspace` branch. The Netlify production site has not been deployed or changed by this branch.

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
- Add the production domain and the Netlify deploy-preview domain you use to the allowed redirect URLs.
- Keep email confirmation enabled unless you intentionally choose otherwise.

In **Authentication → Security and Protection**, enable leaked-password protection. Supabase currently reports this setting as disabled.

## 3. Publish the workspace when Netlify credits return

1. Review the branch and merge it into `main` only when ready.
2. Deploy the updated site to Netlify.
3. Sign in with an existing account; the SQL backfills its profile.
4. Create a client, create an invoice, record a partial payment, and confirm the balance/status updates.
5. Test RLS using a second account to confirm it cannot see the first account's data.

## Current functional boundaries

- Invoice records track invoices already sent elsewhere. GetDueEra does not generate GST-compliant tax invoices.
- Payment entry records payments received from customers; it is not a payment gateway.
- Reminder buttons open a prefilled email in the user's mail application. Email is not sent automatically.
- Paid package checkout and entitlement activation remain disabled. Do not grant paid plans manually from browser code. A future Razorpay integration must verify payment server-side and update `profiles.plan` / `plan_expires_at` through a trusted server function or webhook.
- Dashboard totals are not currency-converted. Avoid mixing currencies when interpreting totals.
