-- MARS AI Food Control v2: only two staff roles (manager, cook) plus owner admin.
-- Apply after access_control.sql and rls_recursion_fix.sql.
-- Cooks may register incoming products and stock movements, but cannot change
-- or delete records and cannot manage staff or system settings.

create or replace function public.is_kitchen_manager_or_admin(target_kitchen_id uuid default null)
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
      and km.role in ('admin','manager')
      and (target_kitchen_id is null or km.kitchen_id = target_kitchen_id)
  );
$$;

revoke all on function public.is_kitchen_manager_or_admin(uuid) from public;
grant execute on function public.is_kitchen_manager_or_admin(uuid) to authenticated;

-- Normalize the staff roles to exactly manager and cook; keep admin for the owner.
alter table public.kitchen_members
  drop constraint if exists kitchen_members_role_check;

update public.kitchen_members
set role = case
  when role = 'kitchen_responsible' then 'cook'
  when role = 'employee' then 'cook'
  else role
end;

alter table public.kitchen_members
  add constraint kitchen_members_role_check
  check (role in ('admin','manager','cook'));

-- Kitchen settings and staff access are manager/admin only for changes.
drop policy if exists "approved kitchen members access kitchen" on public.kitchen;
create policy "kitchen members read kitchen"
on public.kitchen for select to authenticated
using (public.is_kitchen_member(id));
create policy "managers administer kitchen"
on public.kitchen for all to authenticated
using (public.is_kitchen_manager_or_admin(id))
with check (public.is_kitchen_manager_or_admin(id));

-- Operational tables: all approved staff can read; cooks can create entries;
-- only manager/admin can edit or delete.
do $$
declare t text;
begin
  foreach t in array array['suppliers','products','delivery_documents','batches','stock_movements']
  loop
    execute format('drop policy if exists %I on public.%I', 'approved kitchen members access', t);
    execute format('drop policy if exists %I on public.%I', 'staff read operational data', t);
    execute format('drop policy if exists %I on public.%I', 'staff create operational data', t);
    execute format('drop policy if exists %I on public.%I', 'managers update operational data', t);

    execute format(
      'create policy %I on public.%I for select to authenticated using (public.is_kitchen_member())',
      'staff read operational data', t
    );
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.is_kitchen_member())',
      'staff create operational data', t
    );
    execute format(
      'create policy %I on public.%I for update to authenticated using (public.is_kitchen_manager_or_admin()) with check (public.is_kitchen_manager_or_admin())',
      'managers update operational data', t
    );
    execute format(
      'create policy %I on public.%I for delete to authenticated using (public.is_kitchen_manager_or_admin())',
      'managers delete operational data', t
    );
  end loop;
end $$;

-- Configuration and notification routing are manager/admin only.
do $$
declare t text;
begin
  foreach t in array array['reminder_settings','notification_recipients','notifications']
  loop
    execute format('drop policy if exists %I on public.%I', 'approved kitchen members access', t);
    execute format('drop policy if exists %I on public.%I', 'managers manage configuration', t);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.is_kitchen_manager_or_admin()) with check (public.is_kitchen_manager_or_admin())',
      'managers manage configuration', t
    );
  end loop;
end $$;
