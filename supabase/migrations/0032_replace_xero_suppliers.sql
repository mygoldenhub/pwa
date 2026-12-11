-- Replaces every supplier row with the latest webhook list.
-- Run this in the Supabase SQL editor after 0031_xero_suppliers.sql. No app restart is required.

alter table public.xero_suppliers
  add column if not exists first_name text;

alter table public.xero_suppliers
  add column if not exists last_name text;

alter table public.xero_suppliers
  add column if not exists default_currency text;

create or replace function public.replace_xero_suppliers(contacts jsonb)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  inserted integer := 0;
begin
  if auth.role() is distinct from 'service_role' and not public.is_admin() then
    raise exception 'Only admins can replace suppliers.' using errcode = '42501';
  end if;

  if contacts is null or jsonb_typeof(contacts) <> 'array' then
    raise exception 'Supplier list must be a JSON array.';
  end if;

  if jsonb_array_length(contacts) = 0 then
    raise exception 'Supplier list was empty, so existing suppliers were kept.';
  end if;

  delete from public.xero_suppliers
  where true;

  insert into public.xero_suppliers (
    contact_id,
    contact_status,
    name,
    first_name,
    last_name,
    email_address,
    bank_account_details,
    addresses,
    phones,
    updated_date_utc,
    contact_groups,
    is_supplier,
    is_customer,
    default_currency,
    contact_persons,
    has_attachments,
    has_validation_errors
  )
  select
    btrim(c->>'contact_id'),
    nullif(btrim(c->>'contact_status'), ''),
    btrim(c->>'name'),
    nullif(btrim(c->>'first_name'), ''),
    nullif(btrim(c->>'last_name'), ''),
    nullif(btrim(c->>'email_address'), ''),
    nullif(btrim(c->>'bank_account_details'), ''),
    coalesce(c->'addresses', '[]'::jsonb),
    coalesce(c->'phones', '[]'::jsonb),
    nullif(btrim(c->>'updated_date_utc'), '')::timestamptz,
    coalesce(c->'contact_groups', '[]'::jsonb),
    coalesce((c->>'is_supplier')::boolean, false),
    coalesce((c->>'is_customer')::boolean, false),
    nullif(btrim(c->>'default_currency'), ''),
    coalesce(c->'contact_persons', '[]'::jsonb),
    coalesce((c->>'has_attachments')::boolean, false),
    coalesce((c->>'has_validation_errors')::boolean, false)
  from jsonb_array_elements(contacts) as c
  where nullif(btrim(c->>'contact_id'), '') is not null
    and nullif(btrim(c->>'name'), '') is not null;

  get diagnostics inserted = row_count;
  return inserted;
end;
$$;

revoke all on function public.replace_xero_suppliers(jsonb) from public;
revoke all on function public.replace_xero_suppliers(jsonb) from anon;
grant execute on function public.replace_xero_suppliers(jsonb) to service_role;
grant execute on function public.replace_xero_suppliers(jsonb) to authenticated;
