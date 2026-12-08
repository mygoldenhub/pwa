-- Fixes apply_paid_invoice_stock so creating an invoice actually changes quantity_on_hand.
-- The previous function compared the product row to apply_paid_invoice_stock.item_id.
-- item_id is not a function argument, so Postgres aborted the update and left stock unchanged.
-- Run this in the Supabase SQL editor after 0025. No app restart is required.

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
