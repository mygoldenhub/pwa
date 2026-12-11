-- Saves the chosen supplier and the order cost (unit price × purchase count) on each purchase.
-- A purchase does not change xero_products.quantity_on_hand.
-- Run this in the Supabase SQL editor after 0030_purchase_order_reference.sql. No app restart is required.
-- Safe to run again if an earlier version of this function added the purchase count to stock.

alter table public.purchase_orders
  add column if not exists order_reference text not null default '';

alter table public.purchase_orders
  add column if not exists supplier_contact_id text;

alter table public.purchase_orders
  add column if not exists supplier_name text not null default '';

alter table public.purchase_orders
  add column if not exists cost numeric not null default 0 check (cost >= 0);

drop function if exists public.admin_create_purchase_order(text, numeric);
drop function if exists public.admin_create_purchase_order(text, numeric, text);

create or replace function public.admin_create_purchase_order(
  target_item_id text,
  purchase_quantity numeric,
  order_reference text,
  supplier_id text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  cleaned_id text := btrim(coalesce(target_item_id, ''));
  cleaned_reference text := btrim(coalesce(order_reference, ''));
  cleaned_supplier text := btrim(coalesce(supplier_id, ''));
  product_code text;
  product_name text;
  details jsonb;
  price_text text;
  unit_price numeric := 0;
  line_cost numeric := 0;
  buyer_name text := '';
  found_supplier_name text;
begin
  if not public.is_admin() then
    raise exception 'Only admins can create purchase orders.' using errcode = '42501';
  end if;

  if cleaned_id = '' then
    raise exception 'Product is required.';
  end if;

  if purchase_quantity is null or purchase_quantity <= 0 then
    raise exception 'Purchase count must be more than 0.';
  end if;

  if cleaned_reference = '' then
    raise exception 'Order reference is required.';
  end if;

  if cleaned_supplier = '' then
    raise exception 'Supplier is required.';
  end if;

  select s.name
  into found_supplier_name
  from public.xero_suppliers s
  where s.contact_id = cleaned_supplier;

  if not found or found_supplier_name is null or btrim(found_supplier_name) = '' then
    raise exception 'Supplier not found.';
  end if;

  select p.code, p.name, p.sales_details
  into product_code, product_name, details
  from public.xero_products p
  where p.item_id = cleaned_id
    and coalesce(p.name, '') not ilike '%[Archived]%';

  if not found or product_name is null or btrim(product_name) = '' then
    raise exception 'Product not found.' using errcode = 'P0002';
  end if;

  price_text := coalesce(
    nullif(btrim(details->>'UnitPrice'), ''),
    nullif(btrim(details->>'unit_price'), ''),
    nullif(btrim(details->>'unitPrice'), '')
  );
  if price_text is not null then
    begin
      unit_price := price_text::numeric;
    exception when others then
      unit_price := 0;
    end;
  end if;
  if unit_price < 0 then
    unit_price := 0;
  end if;

  line_cost := round(unit_price * purchase_quantity, 2);
  if line_cost < 0 then
    line_cost := 0;
  end if;

  select coalesce(nullif(btrim(u.display_name), ''), split_part(coalesce(u.email, ''), '@', 1), '')
  into buyer_name
  from public.users u
  where u.id = auth.uid();

  insert into public.purchase_orders (
    product_code,
    product_name,
    quantity,
    price,
    cost,
    supplier_contact_id,
    supplier_name,
    ordered_by,
    ordered_by_name,
    order_reference
  )
  values (
    nullif(btrim(coalesce(product_code, '')), ''),
    product_name,
    purchase_quantity,
    unit_price,
    line_cost,
    cleaned_supplier,
    btrim(found_supplier_name),
    auth.uid(),
    coalesce(buyer_name, ''),
    cleaned_reference
  );
end;
$$;

revoke all on function public.admin_create_purchase_order(text, numeric, text, text) from public;
revoke all on function public.admin_create_purchase_order(text, numeric, text, text) from anon;
grant execute on function public.admin_create_purchase_order(text, numeric, text, text) to authenticated;
