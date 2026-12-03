-- Restrict the SECURITY DEFINER auth trigger function to trigger use only.
-- Existing auth.users trigger continues to invoke the function; direct RPC access is unnecessary.
revoke all on function public.handle_new_user() from public, anon, authenticated;
