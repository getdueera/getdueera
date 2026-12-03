-- GetDueEra receivables workspace schema
-- Apply this in the Supabase SQL Editor before publishing dashboard.html.
-- Safe ownership model: every customer-owned row is scoped to auth.uid().

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  plan text not null default 'free' check (plan in ('free','starter','pro','business')),
  plan_expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $gde$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end;
$gde$;

drop trigger if exists on_auth_user_created_getdueera on auth.users;
create trigger on_auth_user_created_getdueera
after insert on auth.users
for each row execute function public.handle_new_user();

-- Trigger execution does not require API callers to execute this SECURITY DEFINER function.
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Backfill profiles for accounts that existed before the workspace was installed.
insert into public.profiles (id, display_name)
select id, coalesce(raw_user_meta_data->>'name', split_part(email,'@',1))
from auth.users
on conflict (id) do nothing;

create table if not exists public.clients (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 160),
  email text,
  company text,
  phone text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id uuid not null references public.clients(id) on delete restrict,
  invoice_number text not null check (length(trim(invoice_number)) between 1 and 80),
  description text,
  amount numeric(12,2) not null check (amount > 0),
  amount_paid numeric(12,2) not null default 0 check (amount_paid >= 0 and amount_paid <= amount),
  currency text not null default 'INR' check (currency in ('INR','USD','EUR','GBP')),
  issue_date date not null default current_date,
  due_date date not null,
  status text not null default 'open' check (status in ('open','partial','paid','cancelled')),
  payment_reference text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, invoice_number)
);

create table if not exists public.invoice_payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  paid_at timestamptz not null default now(),
  method text not null default 'Other' check (method in ('Bank transfer','UPI','Cash','Card','Other')),
  reference text,
  notes text,
  created_at timestamptz not null default now()
);

create index if not exists clients_owner_idx on public.clients(user_id);
create index if not exists invoices_owner_due_idx on public.invoices(user_id,due_date) where status <> 'paid' and status <> 'cancelled';
create index if not exists payments_invoice_idx on public.invoice_payments(user_id,invoice_id,paid_at desc);

alter table public.profiles enable row level security;
alter table public.clients enable row level security;
alter table public.invoices enable row level security;
alter table public.invoice_payments enable row level security;

drop policy if exists "profile owner read" on public.profiles;
create policy "profile owner read" on public.profiles for select to authenticated using ((select auth.uid()) = id);
drop policy if exists "profile owner update" on public.profiles;
create policy "profile owner update" on public.profiles for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

drop policy if exists "clients owner all" on public.clients;
create policy "clients owner all" on public.clients for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
drop policy if exists "invoices owner all" on public.invoices;
create policy "invoices owner all" on public.invoices for all to authenticated using ((select auth.uid()) = user_id) with check (
  (select auth.uid()) = user_id and exists (select 1 from public.clients c where c.id = client_id and c.user_id = (select auth.uid()))
);
drop policy if exists "payments owner all" on public.invoice_payments;
create policy "payments owner all" on public.invoice_payments for all to authenticated using ((select auth.uid()) = user_id) with check (
  (select auth.uid()) = user_id and exists (select 1 from public.invoices i where i.id = invoice_id and i.user_id = (select auth.uid()))
);

-- Limit enforcement is server-side (trigger), not just a browser counter.
create or replace function public.getdueera_plan_limits(p_user uuid)
returns table(plan_name text, client_limit integer, invoice_limit integer)
language sql stable security invoker set search_path = ''
as $gde$
  select case when p.plan_expires_at is not null and p.plan_expires_at <= now() then 'free' else p.plan end,
         case when p.plan = 'business' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 500
              when p.plan = 'pro' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 100
              when p.plan = 'starter' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 25 else 3 end,
         case when p.plan = 'business' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 1000
              when p.plan = 'pro' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 250
              when p.plan = 'starter' and (p.plan_expires_at is null or p.plan_expires_at > now()) then 50 else 5 end
  from public.profiles p where p.id = p_user;
$gde$;

create or replace function public.enforce_getdueera_client_limit()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare lim integer;
begin
  if tg_op = 'INSERT' then
    -- Serialize quota checks per account so simultaneous requests cannot exceed limits.
    perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
    select client_limit into lim from public.getdueera_plan_limits(new.user_id);
    if lim is null then raise exception 'Account profile is not ready. Please sign out and sign in again.'; end if;
    if (select count(*) from public.clients where user_id = new.user_id) >= lim then
      raise exception 'CLIENT_LIMIT_REACHED: Your plan allows % clients. Upgrade your package to add more.', lim;
    end if;
  end if;
  new.updated_at = now();
  return new;
end;
$gde$;

drop trigger if exists clients_plan_limit on public.clients;
create trigger clients_plan_limit before insert or update on public.clients
for each row execute function public.enforce_getdueera_client_limit();

create or replace function public.enforce_getdueera_invoice_limit()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare lim integer;
begin
  if tg_op = 'INSERT' and new.status not in ('paid','cancelled') then
    -- Serialize quota checks per account so simultaneous requests cannot exceed limits.
    perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
    select invoice_limit into lim from public.getdueera_plan_limits(new.user_id);
    if lim is null then raise exception 'Account profile is not ready. Please sign out and sign in again.'; end if;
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

drop trigger if exists invoices_plan_limit on public.invoices;
create trigger invoices_plan_limit before insert or update on public.invoices
for each row execute function public.enforce_getdueera_invoice_limit();

-- Do not allow clients to manufacture payment status or payment history directly.
create or replace function public.guard_getdueera_invoice_payment_fields()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
begin
  if tg_op = 'INSERT' then
    if new.amount_paid <> 0 or new.status <> 'open' then
      raise exception 'Use the Record payment action to add payment history.';
    end if;
  else
    if (new.amount_paid is distinct from old.amount_paid or new.status is distinct from old.status)
       and current_setting('getdueera.payment_write',true) is distinct from 'on' then
      raise exception 'Use the Record payment action to update payment status.';
    end if;
    if new.amount < new.amount_paid then
      raise exception 'Invoice amount cannot be less than payments already recorded.';
    end if;
  end if;
  return new;
end;
$gde$;

drop trigger if exists invoices_payment_guard on public.invoices;
create trigger invoices_payment_guard before insert or update on public.invoices
for each row execute function public.guard_getdueera_invoice_payment_fields();

-- Payment entry is atomic and locks the invoice to prevent overpayment races.
create or replace function public.record_invoice_payment(
  p_invoice_id uuid,
  p_amount numeric,
  p_method text default 'Other',
  p_reference text default null,
  p_paid_at timestamptz default now(),
  p_notes text default null
)
returns public.invoices
language plpgsql security definer set search_path = ''
as $gde$
declare inv public.invoices;
begin
  if auth.uid() is null then raise exception 'You must be signed in.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Payment amount must be greater than zero.'; end if;

  select * into inv from public.invoices
  where id = p_invoice_id and user_id = auth.uid()
  for update;
  if not found then raise exception 'Invoice not found.'; end if;
  if inv.status = 'cancelled' then raise exception 'Cancelled invoices cannot receive payments.'; end if;
  if inv.amount_paid + p_amount > inv.amount then raise exception 'Payment exceeds the outstanding balance.'; end if;

  perform set_config('getdueera.payment_write','on',true);
  insert into public.invoice_payments(user_id,invoice_id,amount,method,reference,paid_at,notes)
  values (auth.uid(),p_invoice_id,p_amount,coalesce(p_method,'Other'),p_reference,p_paid_at, p_notes);

  update public.invoices
  set amount_paid = amount_paid + p_amount,
      status = case when amount_paid + p_amount >= amount then 'paid' else 'partial' end,
      payment_reference = coalesce(p_reference,payment_reference),
      updated_at = now()
  where id = p_invoice_id and user_id = auth.uid()
  returning * into inv;
  return inv;
end;
$gde$;

grant select, insert, update, delete on public.clients to authenticated;
grant select, insert on public.invoices to authenticated;
grant update(invoice_number,description,amount,currency,issue_date,due_date,client_id,notes,payment_reference) on public.invoices to authenticated;
grant select on public.invoice_payments to authenticated;
grant select on public.profiles to authenticated;
-- Remove any inherited table-wide UPDATE grant so users cannot self-upgrade plans.
revoke update on public.profiles from public, anon, authenticated;
grant update(display_name) on public.profiles to authenticated;
revoke all on function public.record_invoice_payment(uuid,numeric,text,text,timestamptz,text) from public, anon;
grant execute on function public.record_invoice_payment(uuid,numeric,text,text,timestamptz,text) to authenticated;
grant execute on function public.getdueera_plan_limits(uuid) to authenticated;

-- Product completion additions (activity timeline and recurring invoice schedules)
-- For existing installations, apply supabase/migrations/20261202_product_completion.sql.
-- GetDueEra product completion migration
-- Adds account-scoped activity history and recurring invoice schedules.
-- Run after supabase/schema.sql.

create table if not exists public.activity_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  invoice_id uuid references public.invoices(id) on delete set null,
  event_type text not null check (event_type in ('invoice_created','invoice_updated','invoice_paid','invoice_cancelled','payment_received','reminder_sent')),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists activity_events_owner_time_idx on public.activity_events(user_id,created_at desc);
alter table public.activity_events enable row level security;
drop policy if exists "activity owner read" on public.activity_events;
create policy "activity owner read" on public.activity_events for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists "activity owner insert" on public.activity_events;
create policy "activity owner insert" on public.activity_events for insert to authenticated with check ((select auth.uid())=user_id);
grant select,insert on public.activity_events to authenticated;

create or replace function public.log_getdueera_invoice_activity()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare evt text; inv_id uuid; owner_id uuid; details_json jsonb;
begin
  owner_id := new.user_id; inv_id := new.id;
  if tg_op='INSERT' then evt := 'invoice_created';
  elsif new.status is distinct from old.status and new.status='paid' then evt := 'invoice_paid';
  elsif new.status is distinct from old.status and new.status='cancelled' then evt := 'invoice_cancelled';
  else evt := 'invoice_updated';
  end if;
  details_json := jsonb_build_object('invoice_number',new.invoice_number,'amount',new.amount,'amount_paid',new.amount_paid,'currency',new.currency,'due_date',new.due_date,'status',new.status,'client_name',(select c.name from public.clients c where c.id=new.client_id));
  insert into public.activity_events(user_id,invoice_id,event_type,details)
  values(owner_id,inv_id,evt,details_json);
  return new;
end;
$gde$;
drop trigger if exists invoices_activity_log on public.invoices;
create trigger invoices_activity_log after insert or update on public.invoices
for each row execute function public.log_getdueera_invoice_activity();

create or replace function public.log_getdueera_payment_activity()
returns trigger language plpgsql security invoker set search_path = ''
as $gde$
declare inv record;
begin
  select i.invoice_number,i.currency,c.name as client_name
  into inv from public.invoices i join public.clients c on c.id=i.client_id
  where i.id=new.invoice_id;
  insert into public.activity_events(user_id,invoice_id,event_type,details)
  values(new.user_id,new.invoice_id,'payment_received',jsonb_build_object('invoice_number',inv.invoice_number,'client_name',inv.client_name,'amount',new.amount,'currency',inv.currency,'method',new.method,'reference',new.reference));
  return new;
end;
$gde$;
drop trigger if exists payments_activity_log on public.invoice_payments;
create trigger payments_activity_log after insert on public.invoice_payments
for each row execute function public.log_getdueera_payment_activity();

create table if not exists public.recurring_invoice_templates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id uuid not null references public.clients(id) on delete restrict,
  invoice_number_prefix text not null check (length(trim(invoice_number_prefix)) between 1 and 60),
  description text,
  amount numeric(12,2) not null check (amount>0),
  currency text not null default 'INR' check (currency in ('INR','USD','EUR','GBP')),
  frequency text not null check (frequency in ('weekly','monthly','quarterly','yearly')),
  next_issue_date date not null,
  anchor_day smallint not null default 1 check (anchor_day between 1 and 31),
  due_days integer not null default 14 check (due_days between 0 and 365),
  active boolean not null default true,
  last_generated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists recurring_templates_owner_next_idx on public.recurring_invoice_templates(user_id,next_issue_date) where active=true;
alter table public.recurring_invoice_templates enable row level security;
drop policy if exists "recurring owner all" on public.recurring_invoice_templates;
create policy "recurring owner all" on public.recurring_invoice_templates for all to authenticated
using ((select auth.uid())=user_id)
with check ((select auth.uid())=user_id and exists(select 1 from public.clients c where c.id=client_id and c.user_id=(select auth.uid())));
grant select,insert,update,delete on public.recurring_invoice_templates to authenticated;

create or replace function public.generate_due_recurring_invoices()
returns integer language plpgsql security definer set search_path = ''
as $gde$
declare t record; period_date date; target_month date; last_day date; months_to_add integer; invoice_no text; generated_count integer:=0;
begin
  for t in select * from public.recurring_invoice_templates where active=true and next_issue_date<=current_date order by next_issue_date for update loop
    period_date:=t.next_issue_date;
    while period_date<=current_date loop
      invoice_no:=t.invoice_number_prefix||'-'||to_char(period_date,'YYYYMMDD');
      begin
        insert into public.invoices(user_id,client_id,invoice_number,description,amount,amount_paid,currency,issue_date,due_date,status,notes)
        values(t.user_id,t.client_id,invoice_no,t.description,t.amount,0,t.currency,period_date,period_date+t.due_days,'open','Automatically generated from recurring invoice schedule')
        on conflict(user_id,invoice_number) do nothing;
        if found then generated_count:=generated_count+1; end if;
      exception when others then
        update public.recurring_invoice_templates set active=false,updated_at=now() where id=t.id;
        insert into public.activity_events(user_id,event_type,details)
        values(t.user_id,'invoice_updated',jsonb_build_object('message','A recurring schedule was paused because invoice generation failed. Review your plan limit and template, then resume it.','schedule_prefix',t.invoice_number_prefix,'error',sqlerrm));
        exit;
      end;
      if t.frequency='weekly' then
        period_date:=period_date+7;
      else
        months_to_add:=case t.frequency when 'monthly' then 1 when 'quarterly' then 3 else 12 end;
        target_month:=(date_trunc('month',period_date)::date+make_interval(months=>months_to_add))::date;
        last_day:=(target_month+interval '1 month - 1 day')::date;
        period_date:=target_month+least(t.anchor_day,extract(day from last_day)::integer)-1;
      end if;
    end loop;
    update public.recurring_invoice_templates set next_issue_date=period_date,last_generated_at=now(),updated_at=now() where id=t.id;
  end loop;
  return generated_count;
end;
$gde$;
revoke all on function public.generate_due_recurring_invoices() from public,anon,authenticated;
grant execute on function public.generate_due_recurring_invoices() to service_role;

-- Supabase supports pg_cron on hosted projects. The job runs once daily and
-- catches up missed dates without duplicating an invoice number.
create extension if not exists pg_cron;
do $gde$
begin
  if not exists(select 1 from cron.job where jobname='getdueera-recurring-invoices') then
    perform cron.schedule('getdueera-recurring-invoices','15 2 * * *','select public.generate_due_recurring_invoices();');
  end if;
end;
$gde$;

-- Automated reminder preferences and delivery log
-- Per-account automated reminder preferences (opt-in) and idempotent delivery log.
create table if not exists public.reminder_preferences (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  days_before_due integer not null default 3 check (days_before_due between 1 and 30),
  repeat_every_days integer not null default 7 check (repeat_every_days between 1 and 30),
  updated_at timestamptz not null default now()
);
alter table public.reminder_preferences enable row level security;
drop policy if exists "reminder prefs owner all" on public.reminder_preferences;
create policy "reminder prefs owner all" on public.reminder_preferences for all to authenticated
using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
grant select,insert,update on public.reminder_preferences to authenticated;

create table if not exists public.reminder_delivery_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  reminder_date date not null,
  status text not null default 'pending' check (status in ('pending','sent','failed')),
  provider_message_id text,
  error_message text,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  unique(invoice_id,reminder_date)
);
create index if not exists reminder_delivery_owner_idx on public.reminder_delivery_log(user_id,created_at desc);
alter table public.reminder_delivery_log enable row level security;
drop policy if exists "reminder log owner read" on public.reminder_delivery_log;
create policy "reminder log owner read" on public.reminder_delivery_log for select to authenticated using ((select auth.uid())=user_id);
grant select on public.reminder_delivery_log to authenticated;

create extension if not exists pg_net;

-- Server-side send-reminder Edge Function permissions (service_role only).
GRANT SELECT ON TABLE public.invoices TO service_role;
GRANT SELECT ON TABLE public.clients TO service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.reminder_delivery_log TO service_role;
GRANT INSERT ON TABLE public.activity_events TO service_role;
