-- Sets the same stock level on many products at once.
-- Run after 0023_xero_products_stock_level.sql. Admins only.

create or replace function public.admin_set_stock_levels(target_item_ids text[], next_level numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can set stock levels.' using errcode = '42501';
  end if;

  if target_item_ids is null or cardinality(target_item_ids) = 0 then
    raise exception 'Choose at least one product.';
  end if;

  if next_level is null or next_level < 0 then
    raise exception 'Stock level must be 0 or more.';
  end if;

  update public.xero_products
  set stock_level = next_level
  where item_id = any (target_item_ids);

  if not found then
    raise exception 'Product not found.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_set_stock_levels(text[], numeric) from public;
revoke all on function public.admin_set_stock_levels(text[], numeric) from anon;
grant execute on function public.admin_set_stock_levels(text[], numeric) to authenticated;
