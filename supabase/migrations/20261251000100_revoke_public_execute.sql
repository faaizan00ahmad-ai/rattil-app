-- QA-R2-08: functions that were only revoked "from anon" (or not revoked at
-- all) could still be run by anon through PUBLIC, which every role belongs
-- to. pause_overdue_families() was one: anyone could trigger the pause job.
--
-- Charter rule: revoke from public and anon, grant to authenticated and
-- service_role. Each function still checks who is calling (office only,
-- own family, and so on); this only stops signed-out callers reaching them.
-- companion_settings() stays open to anon on purpose (Explore Islam free,
-- B-078). supabase/tests/rls_check.sql fails if anything else is open to anon.
do $$
declare f text;
begin
  foreach f in array array[
    'public.add_pay_adjustment(date, uuid, integer, text)',
    'public.admin_dashboard()',
    'public.admin_set_role(uuid, public.app_role)',
    'public.available_slots(uuid)',
    'public.book_makeup(uuid, timestamptz)',
    'public.build_monthly_reports(date)',
    'public.build_payroll(date)',
    'public.cancel_class(uuid, text)',
    'public.change_class_time(uuid, uuid)',
    'public.chat_participants(uuid)',
    'public.confirm_allotment(uuid, uuid, uuid)',
    'public.currency_for_country(text)',
    'public.export_my_data()',
    'public.generate_sessions(date)',
    'public.mark_all_notifications_read()',
    'public.mark_report_read(uuid)',
    'public.open_chat(uuid)',
    -- The pause job: the Admin from the app, pg_cron as the database owner.
    'public.pause_overdue_families()',
    'public.quote_family(uuid)',
    'public.register_device(text, text)',
    'public.remove_pay_adjustment(uuid)',
    'public.save_lesson_log(uuid, text, text, text, text, text, text)',
    'public.set_staff_pay(uuid, public.pay_type, integer, integer, integer)',
    'public.submit_onboarding(text, text, text, jsonb)',
    'public.suggest_teams(uuid, uuid)',
    'public.time_changes_left(uuid)',
    'public.unregister_device(text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
