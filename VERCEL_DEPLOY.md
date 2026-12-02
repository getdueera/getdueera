# Vercel deployment notes

GetDueEra is a plain HTML/CSS/JavaScript site with Supabase Auth and database access from the browser. It does not need a framework build step.

## Project settings

- Repository: `getdueera/getdueera`
- Root directory: repository root
- Production branch: `main`
- Framework preset: Other
- Build command: leave blank
- Output directory: leave blank (serve files from the repository root)
- Install command: leave blank

The repository's `vercel.json` applies baseline security headers and the Content Security Policy. Keep it in the root.

## Supabase Auth

In Supabase Authentication → URL Configuration:
- Site URL: `https://getdueera.vercel.app` until the custom domain is configured.
- Redirect URLs: `https://getdueera.vercel.app/**` and `https://<your-custom-domain>/**` after adding the domain.
- Password recovery should return to the site root, where the password recovery flow is handled.

The Supabase URL and publishable key embedded in the frontend are intended to be public client credentials. Never put a Supabase service-role key, Razorpay secret, or other server secret in HTML, JavaScript, or Vercel's public environment variables.

## Verify after deployment

1. Open the homepage and check browser console/network errors.
2. Test signup and email confirmation.
3. Test login, logout, forgot-password and password recovery.
4. Open `/dashboard.html` while signed out; it should return to the homepage sign-in flow.
5. Sign in and create a client, invoice, and partial payment.
6. Verify security response headers in browser DevTools or with `curl -I https://getdueera.vercel.app`.
7. Test with a second user to verify row-level security.

The receivables workspace requires `supabase/schema.sql` to be applied before dashboard testing. Deploying static files does not install or migrate the Supabase database.
