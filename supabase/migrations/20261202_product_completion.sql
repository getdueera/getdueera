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
create extension if not exists pg_cron with schema pg_catalog;
do $gde$
begin
  if not exists(select 1 from cron.job where jobname='getdueera-recurring-invoices') then
    perform cron.schedule('getdueera-recurring-invoices','15 2 * * *','select public.generate_due_recurring_invoices();');
  end if;
end;
$gde$;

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

create extension if not exists pg_net with schema extensions;
