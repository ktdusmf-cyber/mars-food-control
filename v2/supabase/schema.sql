-- MARS AI Food Control v2: initial private single-kitchen schema
-- Run in Supabase SQL Editor. Never put the service_role key in the browser.

create extension if not exists pgcrypto;

create table if not exists public.kitchen (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Основная кухня',
  train_label text,
  created_at timestamptz not null default now()
);

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.delivery_documents (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchen(id) on delete restrict,
  supplier_id uuid references public.suppliers(id) on delete set null,
  document_number text,
  document_date date,
  received_at timestamptz not null default now(),
  note text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  normalized_name text,
  barcode text,
  qr_payload text,
  default_storage_temp text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists products_barcode_idx on public.products(barcode);
create index if not exists products_name_idx on public.products using gin (to_tsvector('simple', coalesce(name,'')));

create table if not exists public.batches (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  document_id uuid references public.delivery_documents(id) on delete set null,
  manufacture_at timestamptz,
  expires_at timestamptz not null,
  storage_temperature text,
  quantity numeric(12,3) not null check (quantity >= 0),
  unit text not null default 'шт.',
  status text not null default 'active' check (status in ('active','written_off','expired','returned')),
  label_photo_path text,
  source_code text,
  note text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists batches_expiry_idx on public.batches(expires_at) where status = 'active';
create index if not exists batches_product_idx on public.batches(product_id);

create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid not null references public.batches(id) on delete restrict,
  movement_type text not null check (movement_type in ('received','written_off','adjustment','returned')),
  quantity numeric(12,3) not null check (quantity > 0),
  reason text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.reminder_settings (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchen(id) on delete cascade,
  hours_before integer not null check (hours_before >= 0),
  enabled boolean not null default true,
  unique(kitchen_id, hours_before)
);

create table if not exists public.notification_recipients (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchen(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  recipient_type text not null check (recipient_type in ('kitchen_responsible','manager')),
  unique(kitchen_id, user_id, recipient_type)
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid references public.batches(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  notification_type text not null,
  scheduled_for timestamptz,
  sent_at timestamptz,
  delivery_status text not null default 'pending' check (delivery_status in ('pending','sent','failed','seen')),
  message text not null,
  created_at timestamptz not null default now()
);

-- Enable row-level security. Initial policy: authenticated members can use the
-- workspace; later we will tighten this to the specific kitchen membership.
do $$
declare t text;
begin
  foreach t in array array['kitchen','suppliers','delivery_documents','products','batches','stock_movements','reminder_settings','notification_recipients','notifications']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "authenticated workspace access" on public.%I', t);
    execute format('create policy "authenticated workspace access" on public.%I for all to authenticated using (true) with check (true)', t);
  end loop;
end $$;

insert into public.kitchen (name)
select 'Основная кухня'
where not exists (select 1 from public.kitchen);

insert into public.reminder_settings (kitchen_id, hours_before)
select k.id, v.hours_before
from public.kitchen k
cross join (values (24),(12),(3),(0)) as v(hours_before)
on conflict (kitchen_id, hours_before) do nothing;
