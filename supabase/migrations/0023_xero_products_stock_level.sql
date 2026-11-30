-- Minimum stock level set in the admin dashboard, not synced from Xero.
-- Default is 0. The hourly product sync does not write this column, so a saved level stays put.
-- Only admins can change it, and only this column.

alter table public.xero_products
  add column if not exists stock_level numeric not null default 0;

alter table public.xero_products
  drop constraint if exists xero_products_stock_level_check;

alter table public.xero_products
  add constraint xero_products_stock_level_check check (stock_level >= 0);

create or replace function public.admin_set_stock_level(target_item_id text, next_level numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can set stock levels.' using errcode = '42501';
  end if;

  if target_item_id is null or btrim(target_item_id) = '' then
    raise exception 'Product is required.';
  end if;

  if next_level is null or next_level < 0 then
    raise exception 'Stock level must be 0 or more.';
  end if;

  update public.xero_products
  set stock_level = next_level
  where item_id = btrim(target_item_id);

  if not found then
    raise exception 'Product not found.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_set_stock_level(text, numeric) from public;
revoke all on function public.admin_set_stock_level(text, numeric) from anon;
grant execute on function public.admin_set_stock_level(text, numeric) to authenticated;
