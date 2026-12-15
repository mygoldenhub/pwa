-- Saves an edited purchase order after Make reports Success.
-- Run this in the Supabase SQL editor. No app restart is required.

create or replace function public.admin_update_purchase_order(
  purchase_id uuid,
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
  cleaned_reference text := btrim(coalesce(order_reference, ''));
  cleaned_supplier text := btrim(coalesce(supplier_id, ''));
  found_supplier_name text;
  unit_price numeric;
  line_cost numeric := 0;
begin
  if not public.is_admin() then
    raise exception 'Only admins can update a purchase order.' using errcode = '42501';
  end if;

  if purchase_id is null then
    raise exception 'Purchase order is required.';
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

  select p.price
  into unit_price
  from public.purchase_orders p
  where p.id = purchase_id;

  if not found then
    raise exception 'Purchase order not found.' using errcode = 'P0002';
  end if;

  line_cost := round(coalesce(unit_price, 0) * purchase_quantity, 2);
  if line_cost < 0 then
    line_cost := 0;
  end if;

  update public.purchase_orders
  set quantity = purchase_quantity,
      order_reference = cleaned_reference,
      supplier_contact_id = cleaned_supplier,
      supplier_name = btrim(found_supplier_name),
      cost = line_cost
  where id = purchase_id;
end;
$$;

revoke all on function public.admin_update_purchase_order(uuid, numeric, text, text) from public;
revoke all on function public.admin_update_purchase_order(uuid, numeric, text, text) from anon;
grant execute on function public.admin_update_purchase_order(uuid, numeric, text, text) to authenticated;
