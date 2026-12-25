-- MARS AI Food Control v2: safe, atomic stock write-off.
-- Apply in Supabase SQL Editor after manager_cook_roles.sql.
-- Locks the batch row so two employees cannot write off more than the remaining balance.

create or replace function public.write_off_batch(
  p_batch_id uuid,
  p_quantity numeric,
  p_reason text default null
)
returns numeric
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_balance numeric(12,3);
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Требуется войти в систему.';
  end if;

  if not public.is_kitchen_member() then
    raise exception 'Нет доступа к кухне.';
  end if;

  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Количество списания должно быть больше нуля.';
  end if;

  perform 1 from public.batches where id = p_batch_id for update;
  if not found then
    raise exception 'Партия не найдена.';
  end if;

  select coalesce(sum(
    case
      when movement_type in ('received','returned') then quantity
      when movement_type = 'written_off' then -quantity
      else 0
    end
  ),0)
  into v_balance
  from public.stock_movements
  where batch_id = p_batch_id;

  if p_quantity > v_balance then
    raise exception 'Нельзя списать больше остатка. Доступно: %', v_balance;
  end if;

  insert into public.stock_movements
    (batch_id, movement_type, quantity, reason, created_by)
  values
    (p_batch_id, 'written_off', p_quantity, nullif(trim(p_reason),''), v_user_id);

  return v_balance - p_quantity;
end;
$$;

revoke all on function public.write_off_batch(uuid,numeric,text) from public;
grant execute on function public.write_off_batch(uuid,numeric,text) to authenticated;
