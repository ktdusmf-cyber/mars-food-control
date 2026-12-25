-- MARS AI Food Control v2: API grants and realtime support
-- Run once in Supabase SQL Editor after schema.sql.
-- RLS policies remain the gatekeeper; this does not disable RLS.

grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.kitchen,
  public.suppliers,
  public.delivery_documents,
  public.products,
  public.batches,
  public.stock_movements,
  public.reminder_settings,
  public.notification_recipients,
  public.notifications
to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'batches'
    ) then
      alter publication supabase_realtime add table public.batches;
    end if;
  end if;
end $$;
