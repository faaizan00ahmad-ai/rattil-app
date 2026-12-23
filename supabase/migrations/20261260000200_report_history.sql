-- B-137: the QC can edit and resend a daily report. The family sees the
-- latest (marked unread again), and the earlier version is kept.
create table public.daily_report_versions (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.daily_reports (session_id) on delete cascade,
  qc_notes text,
  minutes_taught smallint,
  recitation smallint,
  tajweed smallint,
  focus smallint,
  homework_status text,
  sent_at timestamptz not null,       -- when this version went to the family
  replaced_at timestamptz not null default now()
);
create index on public.daily_report_versions (session_id, sent_at desc);
alter table public.daily_report_versions enable row level security;

-- Whoever may read the report may read its earlier versions (the policy's
-- subquery runs under the reader's own rights on daily_reports). Rows are
-- written only by the trigger below.
create policy "see earlier versions of a report I can see" on public.daily_report_versions for select to authenticated
  using (exists (select 1 from public.daily_reports d where d.session_id = daily_report_versions.session_id and d.sent_at is not null));
revoke insert, update, delete on public.daily_report_versions from anon, authenticated;

create or replace function private.keep_report_version()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- A new send of a report that was already sent: keep the old one.
  if old.sent_at is not null and new.sent_at is distinct from old.sent_at then
    insert into public.daily_report_versions
      (session_id, qc_notes, minutes_taught, recitation, tajweed, focus, homework_status, sent_at)
    values (old.session_id, old.qc_notes, old.minutes_taught, old.recitation, old.tajweed, old.focus,
            old.homework_status, old.sent_at);
    new.read_at := null;   -- the family sees the update as new
  end if;
  return new;
end $$;
revoke execute on function private.keep_report_version() from public, anon, authenticated;

create trigger keep_report_version before update on public.daily_reports
  for each row execute function private.keep_report_version();
