-- Saves the status Make returns with a new purchase order.
-- Run this in the Supabase SQL editor after 0034_purchase_order_number.sql. No app restart is required.

alter table public.purchase_orders
  add column if not exists status text;

drop function if exists public.admin_set_purchase_order_number(uuid, text);

create or replace function public.admin_set_purchase_order_number(
  order_id uuid,
  new_order_num text,
  new_status text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  cleaned_num text := btrim(coalesce(new_order_num, ''));
  cleaned_status text := btrim(coalesce(new_status, ''));
begin
  if not public.is_admin() then
    raise exception 'Only admins can save an order number.' using errcode = '42501';
  end if;

  if order_id is null then
    raise exception 'Purchase order is required.';
  end if;

  if cleaned_num = '' then
    raise exception 'Order number is required.';
  end if;

  if cleaned_status = '' then
    raise exception 'Status is required.';
  end if;

  update public.purchase_orders
  set order_num = cleaned_num,
      status = cleaned_status
  where id = order_id;

  if not found then
    raise exception 'Purchase order not found.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_set_purchase_order_number(uuid, text, text) from public;
revoke all on function public.admin_set_purchase_order_number(uuid, text, text) from anon;
grant execute on function public.admin_set_purchase_order_number(uuid, text, text) to authenticated;
