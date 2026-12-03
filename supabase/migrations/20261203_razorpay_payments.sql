-- Razorpay one-time 30-day plan checkout. Payment records are writable only by server-side service role.
create table if not exists public.razorpay_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_key text not null check (plan_key in ('starter','pro','business')),
  amount_paise integer not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  razorpay_order_id text not null unique,
  razorpay_payment_id text unique,
  status text not null default 'created' check (status in ('created','paid','failed')),
  paid_at timestamptz,
  plan_expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists razorpay_orders_user_created_idx on public.razorpay_orders(user_id, created_at desc);
alter table public.razorpay_orders enable row level security;
drop policy if exists "Razorpay order owner read" on public.razorpay_orders;
create policy "Razorpay order owner read" on public.razorpay_orders for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.razorpay_orders from anon, authenticated;
grant select on public.razorpay_orders to authenticated;
grant all on public.razorpay_orders to service_role;
grant update(plan, plan_expires_at, updated_at) on public.profiles to service_role;

create or replace function public.complete_razorpay_order(p_razorpay_order_id text, p_payment_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  o public.razorpay_orders%rowtype;
  old_expiry timestamptz;
  new_expiry timestamptz;
begin
  select * into o from public.razorpay_orders
  where razorpay_order_id = p_razorpay_order_id
  for update;
  if not found then raise exception 'Payment order not found'; end if;
  if o.status = 'paid' then
    return jsonb_build_object('status','paid','plan',o.plan_key,'expires_at',o.plan_expires_at,'already_processed',true);
  end if;
  if coalesce(p_payment_id,'') = '' then raise exception 'Payment ID is required'; end if;

  select plan_expires_at into old_expiry from public.profiles where id = o.user_id for update;
  new_expiry := greatest(coalesce(old_expiry, now()), now()) + interval '30 days';

  insert into public.profiles(id, plan, plan_expires_at)
  values(o.user_id, o.plan_key, new_expiry)
  on conflict(id) do update set
    plan = excluded.plan,
    plan_expires_at = excluded.plan_expires_at,
    updated_at = now();

  update public.razorpay_orders
  set status='paid', razorpay_payment_id=p_payment_id, paid_at=now(),
      plan_expires_at=new_expiry, updated_at=now()
  where id=o.id;

  return jsonb_build_object('status','paid','plan',o.plan_key,'expires_at',new_expiry,'already_processed',false);
end;
$$;
revoke all on function public.complete_razorpay_order(text,text) from public, anon, authenticated;
grant execute on function public.complete_razorpay_order(text,text) to service_role;
