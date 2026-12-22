-- Checks B-072 (QV-01): a free reading account can be deleted. Runs on top of
-- supabase/demo_people.sql and supabase/demo_donations.sql, in a transaction
-- that rolls back. The delete-account Edge Function calls erase_reader (as
-- the service role) and then deletes the login; this does the same.
--   * only the service role may call erase_reader / erase_parent;
--   * erase_reader refuses any account that is not a reader;
--   * after it and the login deletion: bookmarks, place, notices and pushes
--     are gone; the reader's gift is kept, with no donor, name or message.
begin;
-- Supabase gives the service role the public schema; the test stub does not.
grant usage on schema public to service_role;

-- Hamza (reader) bookmarks, saves his place, gives £10 that is paid.
-- (Saved as the owner: the Read side is off until the text is reviewed.)
insert into public.reader_bookmarks (user_id, surah, ayah) values ('d0000000-0000-4000-8000-0000000000e1', 2, 255);
insert into public.reader_progress (user_id, surah, ayah) values ('d0000000-0000-4000-8000-0000000000e1', 18, 10);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
select set_config('test.gift', public.start_donation('d0000000-0000-4000-8000-00000000dc02', 1000, 'GBP', false, false,
                                                    'For the masjid', false)::text, true);
do $$ begin
  begin
    perform public.erase_reader(auth.uid());
    raise exception 'FAIL: a reader called erase_reader';
  exception when insufficient_privilege then null; end;
  begin
    perform public.erase_parent(auth.uid());
    raise exception 'FAIL: a reader called erase_parent';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select public.stripe_donation_completed(current_setting('test.gift')::uuid, 'cs_hamza', null, 'pi_hamza', 1000, 'gbp');
insert into public.notifications (user_id, kind, title) values ('d0000000-0000-4000-8000-0000000000e1', 'x', 'Hello');
insert into public.device_tokens (token, user_id, platform) values ('tok-hamza', 'd0000000-0000-4000-8000-0000000000e1', 'android');

do $$ begin
  assert has_function_privilege('service_role', 'public.erase_reader(uuid)', 'execute'), 'service role may erase';
  assert not has_function_privilege('authenticated', 'public.erase_reader(uuid)', 'execute'), 'signed in may not';
  assert not has_function_privilege('anon', 'public.erase_reader(uuid)', 'execute'), 'anon may not';
  assert (select donor_name from public.donations where id = current_setting('test.gift')::uuid) = 'Hamza', 'named before';
end $$;

set local role service_role;
do $$ begin
  -- Not a reader: refused (a parent goes through erase_parent; staff by the admin).
  begin
    perform public.erase_reader('d0000000-0000-4000-8000-0000000000a0');
    raise exception 'FAIL: erase_reader erased a parent';
  exception when insufficient_privilege then null; end;
  begin
    perform public.erase_reader('d0000000-0000-4000-8000-000000000012');
    raise exception 'FAIL: erase_reader erased a QC';
  exception when insufficient_privilege then null; end;
  perform public.erase_reader('d0000000-0000-4000-8000-0000000000e1');
end $$;
reset role;
delete from auth.users where id = 'd0000000-0000-4000-8000-0000000000e1';

do $$
declare g record;
begin
  assert not exists (select 1 from public.profiles where id = 'd0000000-0000-4000-8000-0000000000e1'), 'profile gone';
  assert not exists (select 1 from public.reader_bookmarks where user_id = 'd0000000-0000-4000-8000-0000000000e1'), 'bookmarks gone';
  assert not exists (select 1 from public.reader_progress where user_id = 'd0000000-0000-4000-8000-0000000000e1'), 'place gone';
  assert not exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000e1'), 'notices gone';
  assert not exists (select 1 from public.device_tokens where token = 'tok-hamza'), 'push token gone';
  select * into g from public.donations where id = current_setting('test.gift')::uuid;
  assert g.id is not null, 'the gift is kept for the accounts';
  assert g.status = 'paid' and g.amount_cents = 1000 and g.currency = 'GBP' and g.receipt_no is not null, 'amount and receipt kept';
  assert g.donor_id is null and g.donor_name = '' and g.message is null and g.anonymous, 'gift anonymised';
end $$;

-- A parent's gifts are anonymised the same way (erase_parent).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
select set_config('test.gift2', public.start_donation('d0000000-0000-4000-8000-00000000dc02', 2000, 'GBP', false, false,
                                                     'From the Rahmans', false)::text, true);
reset role;
set local role service_role;
select public.erase_parent('d0000000-0000-4000-8000-0000000000b0');
reset role;
do $$ begin
  assert (select donor_name = '' and message is null from public.donations where id = current_setting('test.gift2')::uuid),
         'parent''s gift anonymised';
  assert not exists (select 1 from public.families where parent_id = 'd0000000-0000-4000-8000-0000000000b0'), 'family erased';
end $$;

select 'ACCOUNT DELETION CHECKS PASSED';
rollback;
