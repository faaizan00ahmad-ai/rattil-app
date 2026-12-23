-- B-156: office screens update by themselves. Supabase Realtime sends row
-- changes of these tables to the app (Row Level Security still decides who
-- sees which row); the app also fetches again every 30 seconds.
do $$
declare t text;
begin
  if exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['class_sessions', 'requests', 'notifications'] loop
      if not exists (select 1 from pg_catalog.pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
