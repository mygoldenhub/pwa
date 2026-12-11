-- Xero supplier contacts. One row per ContactID.
-- Addresses, phones, groups, and contact persons stay as JSON because those lists differ by supplier.
-- Run this in the Supabase SQL editor. No app restart is required.

create table if not exists public.xero_suppliers (
  contact_id text primary key,
  contact_status text,
  name text not null,
  first_name text,
  last_name text,
  email_address text,
  bank_account_details text,
  addresses jsonb not null default '[]'::jsonb,
  phones jsonb not null default '[]'::jsonb,
  updated_date_utc timestamptz,
  contact_groups jsonb not null default '[]'::jsonb,
  is_supplier boolean not null default false,
  is_customer boolean not null default false,
  default_currency text,
  contact_persons jsonb not null default '[]'::jsonb,
  has_attachments boolean not null default false,
  has_validation_errors boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists xero_suppliers_name_idx on public.xero_suppliers (name);
create index if not exists xero_suppliers_is_supplier_idx on public.xero_suppliers (is_supplier);

alter table public.xero_suppliers enable row level security;

drop policy if exists "xero_suppliers_admin_select" on public.xero_suppliers;
create policy "xero_suppliers_admin_select"
on public.xero_suppliers
for select
to authenticated
using (public.is_admin());

revoke all on public.xero_suppliers from anon, authenticated;
grant select on public.xero_suppliers to authenticated;
