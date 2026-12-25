-- MARS AI Food Control v2: restrict workspace access to explicitly approved users.
-- Run once in Supabase SQL Editor as project owner.
-- This migration preserves existing kitchen, products, batches and stock history.

create table if not exists public.kitchen_members (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchen(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'employee' check (role in ('admin','manager','kitchen_responsible','employee')),
  created_at timestamptz not null default now(),
  unique (kitchen_id, user_id)
);

alter table public.kitchen_members enable row level security;

drop policy if exists "members can view own membership" on public.kitchen_members;
create policy "members can view own membership"
on public.kitchen_members for select to authenticated
using (user_id = auth.uid());

drop policy if exists "admins manage kitchen memberships" on public.kitchen_members;
create policy "admins manage kitchen memberships"
on public.kitchen_members for all to authenticated
using (
  exists (
    select 1 from public.kitchen_members admin_member
    where admin_member.kitchen_id = kitchen_members.kitchen_id
      and admin_member.user_id = auth.uid()
      and admin_member.role = 'admin'
  )
)
with check (
  exists (
    select 1 from public.kitchen_members admin_member
    where admin_member.kitchen_id = kitchen_members.kitchen_id
      and admin_member.user_id = auth.uid()
      and admin_member.role = 'admin'
  )
);

-- Bootstrap the existing administrator account used during the first live test.
-- This UUID belongs to the account that created the two verified test batches.
insert into public.kitchen_members (kitchen_id, user_id, role)
select k.id, '0eef9b6e-5890-4fed-a68d-5ff4d0dbb99d'::uuid, 'admin'
from public.kitchen k
where k.name = 'Основная кухня'
on conflict (kitchen_id, user_id) do update set role = 'admin';

-- Remove the initial broad policy from every workspace table.
drop policy if exists "authenticated workspace access" on public.kitchen;
drop policy if exists "authenticated workspace access" on public.suppliers;
drop policy if exists "authenticated workspace access" on public.delivery_documents;
drop policy if exists "authenticated workspace access" on public.products;
drop policy if exists "authenticated workspace access" on public.batches;
drop policy if exists "authenticated workspace access" on public.stock_movements;
drop policy if exists "authenticated workspace access" on public.reminder_settings;
drop policy if exists "authenticated workspace access" on public.notification_recipients;
drop policy if exists "authenticated workspace access" on public.notifications;

-- The kitchen row is visible only to members of that exact kitchen.
create policy "approved kitchen members access kitchen"
on public.kitchen for all to authenticated
using (
  exists (select 1 from public.kitchen_members m
          where m.kitchen_id = kitchen.id and m.user_id = auth.uid())
)
with check (
  exists (select 1 from public.kitchen_members m
          where m.kitchen_id = kitchen.id and m.user_id = auth.uid())
);

-- This first deployment has one shared kitchen. Tables without kitchen_id
-- are available only to authenticated users explicitly listed as kitchen members.
do $$
declare t text;
begin
  foreach t in array array[
    'suppliers','products','delivery_documents','batches',
    'stock_movements','reminder_settings','notification_recipients','notifications'
  ]
  loop
    execute format(
      'create policy %I on public.%I for all to authenticated using (exists (select 1 from public.kitchen_members m where m.user_id = auth.uid())) with check (exists (select 1 from public.kitchen_members m where m.user_id = auth.uid()))',
      'approved kitchen members access', t
    );
  end loop;
end $$;

grant select, insert, update, delete on public.kitchen_members to authenticated;
