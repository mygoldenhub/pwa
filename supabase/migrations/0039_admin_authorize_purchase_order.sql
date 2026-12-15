-- Sets a purchase order's status to Authorized after Make approves it.
-- Run this in the Supabase SQL editor. No app restart is required.

create or replace function public.admin_authorize_purchase_order(purchase_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can approve a purchase order.' using errcode = '42501';
  end if;

  if purchase_id is null then
    raise exception 'Purchase order is required.';
  end if;

  update public.purchase_orders
  set status = 'Authorized'
  where id = purchase_id;

  if not found then
    raise exception 'Purchase order not found.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_authorize_purchase_order(uuid) from public;
revoke all on function public.admin_authorize_purchase_order(uuid) from anon;
grant execute on function public.admin_authorize_purchase_order(uuid) to authenticated;
