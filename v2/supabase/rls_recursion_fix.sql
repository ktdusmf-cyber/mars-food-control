-- MARS AI Food Control v2: remove recursive RLS checks from kitchen_members.
-- Run in Supabase SQL Editor as project owner AFTER access_control.sql.
-- This is a corrective migration; it preserves all business data.

create or replace function public.is_kitchen_member(target_kitchen_id uuid default null)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.kitchen_members km
    where km.user_id = auth.uid()
      and (target_kitchen_id is null or km.kitchen_id = target_kitchen_id)
  );
$$;

create or replace function public.is_kitchen_admin(target_kitchen_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.kitchen_members km
    where km.user_id = auth.uid()
      and km.kitchen_id = target_kitchen_id
      and km.role = 'admin'
  );
$$;

revoke all on function public.is_kitchen_member(uuid) from public;
revoke all on function public.is_kitchen_admin(uuid) from public;
grant execute on function public.is_kitchen_member(uuid) to authenticated;
grant execute on function public.is_kitchen_admin(uuid) to authenticated;

drop policy if exists "members can view own membership" on public.kitchen_members;
drop policy if exists "admins manage kitchen memberships" on public.kitchen_members;

create policy "members view own or admins view kitchen memberships"
on public.kitchen_members for select to authenticated
using (user_id = auth.uid() or public.is_kitchen_admin(kitchen_id));

create policy "admins manage kitchen memberships"
on public.kitchen_members for all to authenticated
using (public.is_kitchen_admin(kitchen_id))
with check (public.is_kitchen_admin(kitchen_id));

drop policy if exists "approved kitchen members access kitchen" on public.kitchen;
create policy "approved kitchen members access kitchen"
on public.kitchen for all to authenticated
using (public.is_kitchen_member(id))
with check (public.is_kitchen_member(id));

do $$
declare t text;
begin
  foreach t in array array[
    'suppliers','products','delivery_documents','batches',
    'stock_movements','reminder_settings','notification_recipients','notifications'
  ]
  loop
    execute format('drop policy if exists %I on public.%I', 'approved kitchen members access', t);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.is_kitchen_member()) with check (public.is_kitchen_member())',
      'approved kitchen members access', t
    );
  end loop;
end $$;
