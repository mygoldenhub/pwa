-- After an invoice reduces on-hand stock, tell admins when it is under the product's stock level.
-- Run after 0022_paid_invoice_stock.sql and 0023_xero_products_stock_level.sql.

create table if not exists public.stock_alerts (
  id uuid primary key default gen_random_uuid(),
  item_id text,
  message text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists stock_alerts_created_idx
  on public.stock_alerts (created_at desc);

alter table public.stock_alerts enable row level security;

drop policy if exists "stock_alerts_admin_select" on public.stock_alerts;
create policy "stock_alerts_admin_select"
on public.stock_alerts
for select
to authenticated
using (public.is_admin());

drop policy if exists "stock_alerts_admin_update" on public.stock_alerts;
create policy "stock_alerts_admin_update"
on public.stock_alerts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

revoke all on public.stock_alerts from anon, authenticated;
grant select, update on public.stock_alerts to authenticated;

create or replace function public.apply_paid_invoice_stock(lines jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  line jsonb;
  line_item_id text;
  item_code text;
  qty numeric;
  matched_id text;
  product_name text;
  new_qty numeric;
  min_level numeric;
  qty_text text;
  did_update boolean;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if lines is null or jsonb_typeof(lines) <> 'array' then
    return;
  end if;

  for line in select value from jsonb_array_elements(lines)
  loop
    line_item_id := nullif(btrim(coalesce(line->>'item_id', '')), '');
    item_code := nullif(btrim(coalesce(line->>'item_code', '')), '');
    matched_id := null;
    product_name := null;
    new_qty := null;
    min_level := null;
    did_update := false;
    begin
      qty := (line->>'quantity')::numeric;
    exception when others then
      qty := null;
    end;
    if qty is null or qty <= 0 then
      continue;
    end if;

    if line_item_id is not null then
      update public.xero_products
      set quantity_on_hand = greatest(0, coalesce(quantity_on_hand, 0) - qty)
      where public.xero_products.item_id = line_item_id
      returning
        public.xero_products.item_id,
        public.xero_products.name,
        public.xero_products.quantity_on_hand,
        coalesce(public.xero_products.stock_level, 0)
      into matched_id, product_name, new_qty, min_level;
      did_update := found;
    elsif item_code is not null then
      update public.xero_products
      set quantity_on_hand = greatest(0, coalesce(quantity_on_hand, 0) - qty)
      where code = item_code
      returning
        public.xero_products.item_id,
        public.xero_products.name,
        public.xero_products.quantity_on_hand,
        coalesce(public.xero_products.stock_level, 0)
      into matched_id, product_name, new_qty, min_level;
      did_update := found;
    end if;

    if did_update and new_qty is not null and min_level is not null and new_qty <= min_level then
      if new_qty = trunc(new_qty) then
        qty_text := to_char(new_qty, 'FM999999999999');
      else
        qty_text := to_char(new_qty, 'FM999999999990.999999');
      end if;
      -- A failed notice must not undo the stock change above.
      begin
        insert into public.stock_alerts (item_id, message)
        values (
          matched_id,
          coalesce(nullif(btrim(product_name), ''), 'Product') || ' stock is ' || qty_text || ' now.'
        );
      exception when others then
        raise warning 'stock alert was not saved: %', sqlerrm;
      end;
    end if;
  end loop;
end;
$$;

revoke all on function public.apply_paid_invoice_stock(jsonb) from public;
grant execute on function public.apply_paid_invoice_stock(jsonb) to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'stock_alerts'
    ) then
      execute 'alter publication supabase_realtime add table public.stock_alerts';
    end if;
  end if;
end $$;
