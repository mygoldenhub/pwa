-- Purchase orders shown on the admin Purchase Order tab.
-- Run this in the Supabase SQL editor. No app restart is required.

create table if not exists public.purchase_orders (
  id uuid primary key default gen_random_uuid(),
  product_code text,
  product_name text not null,
  quantity numeric not null check (quantity > 0),
  price numeric not null default 0 check (price >= 0),
  ordered_by uuid references public.users (id) on delete set null,
  ordered_by_name text not null default '',
  order_reference text not null default '',
  ordered_at timestamptz not null default now()
);

create index if not exists purchase_orders_ordered_at_idx
  on public.purchase_orders (ordered_at desc);

alter table public.purchase_orders enable row level security;

drop policy if exists "purchase_orders_admin_select" on public.purchase_orders;
create policy "purchase_orders_admin_select"
on public.purchase_orders
for select
to authenticated
using (public.is_admin());

revoke all on public.purchase_orders from anon, authenticated;
grant select on public.purchase_orders to authenticated;
