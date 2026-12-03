create or replace function public.enforce_getdueera_client_limit()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare lim integer;
begin
  if tg_op = 'INSERT' then
    -- Serialize quota checks per account so simultaneous requests cannot exceed limits.
    perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
    select client_limit into lim from public.getdueera_plan_limits(new.user_id);
    if (lim is null then raise exception 'Account profile is not ready. Please sign out and sign in again.'; end if;
    if (select count(*) from public.clients where user_id = new.user_id) >= lim then
      raise exception 'CLIENT_LIMIT_REACHED: Your plan allows % clients. Upgrade your package to add more.', lim;
    end if;
  end if;
  new.updated_at = now();
  return new;
end;
$gde$;

create or replace function public.enforce_getdueera_invoice_limit()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare lim integer;
begin
  if tg_op = 'INSERT' and new.status not in ('paid','cancelled') then
    -- Serialize quota checks per account so simultaneous requests cannot exceed limits.
    perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
    select invoice_limit into lim from public.getdueera_plan_limits(new.user_id);
    if (lim is null then raise exception 'Account profile is not ready. Please sign out and sign in again.'; end if;
    if (select count(*) from public.invoices where user_id = new.user_id and status not in ('paid','cancelled')) >= lim then
      raise exception 'INVOICE_LIMIT_REACHED: Your plan allows % active invoices. Upgrade your package to add more.', lim;
    end if;
  elsif tg_op = 'UPDATE' and old.status in ('paid','cancelled') and new.status not in ('paid','cancelled') then
    perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
    select invoice_limit into lim from public.getdueera_plan_limits(new.user_id);
    if (select count(*) from public.invoices where user_id = new.user_id and status not in ('paid','cancelled')) >= lim then
      raise exception 'INVOICE_LIMIT_REACHED: Your plan allows % active invoices.', lim;
    end if;
  end if;
  new.updated_at = now();
  return new;
end;
$gde$;
