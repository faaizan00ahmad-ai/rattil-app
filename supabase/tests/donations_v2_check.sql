-- Checks donations v2, on top of supabase/demo_people.sql and
-- supabase/demo_donations.sql. Runs in a transaction and rolls back.
--   the owner's default funds are added once; guests read the Donate page
--   (donation_catalog) but nothing else; an anonymous login (guest donor)
--   has no profile and sees only its own gifts; only the Admin edits funds
--   and payment settings; PKR goes through the Pakistani gateway, one-off
--   only; gateway results are service-role only, idempotent, and a wrong
--   amount is never marked paid.
begin;

-- Supabase's auth.users has is_anonymous; the test stub may not.
alter table auth.users add column if not exists is_anonymous boolean not null default false;

-- ---------------------------------------------------------------- default funds, once
do $$ begin
  assert (select count(*) from public.donation_causes where id::text like 'fd000000-%') = 10, 'ten default funds';
  assert (select string_agg(name, '|' order by sort) from public.donation_causes where id::text like 'fd000000-%')
    = 'Sadaqah Jariyah|Build a water well|Masjid|Feed the poor|Give water|Gift a Quran|Sponsor a student|'
      'Help teach the Quran|General Sadaqah|Zakat', 'in the owner''s order';
  assert (select is_zakat from public.donation_causes where name = 'Zakat'), 'Zakat is its own fund';
  assert (select count(*) from public.donation_causes where impact_line <> '' and id::text like 'fd000000-%') = 0,
    'no impact claims are made up';
  perform private.seed_default_funds();
  perform private.seed_default_funds();
  assert (select count(*) from public.donation_causes) = 10, 'seeding again adds nothing';
end $$;

-- ---------------------------------------------------------------- signed out (anon)
set local role anon;
do $$ declare c jsonb; begin
  c := public.donation_catalog();
  assert (c -> 'settings' ->> 'enabled')::boolean, 'donations on in the demo';
  assert jsonb_array_length(c -> 'funds') = 9, 'guests see the 9 open funds (Zakat needs a policy)';
  assert (c -> 'gateways' ->> 'stripe')::boolean and not (c -> 'gateways' ->> 'pk')::boolean, 'Stripe on, Pakistan off';
  assert c::text not like '%secret%' and c::text not like '%key%', 'no keys in the catalog';
  begin
    perform count(*) from public.donations;
    raise exception 'FAIL: anon read donations';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, false, 'a@b.co');
    raise exception 'FAIL: anon gave without a login';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_save_fund(null, 'X', '', 'heart', '', '{}', '{}', '{}', null, null, false, true);
    raise exception 'FAIL: anon made a fund';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.gateway_donation_result('pk', 'trk', 'paid', null, 1, 'PKR');
    raise exception 'FAIL: anon reported a payment';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- guests: anonymous logins
insert into auth.users (id, email, is_anonymous) values
  ('ee000000-0000-4000-8000-0000000000a1', null, true),
  ('ee000000-0000-4000-8000-0000000000a2', null, true);
do $$ begin
  assert not exists (select 1 from public.profiles where id::text like 'ee000000-%'), 'a guest login has no profile';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'ee000000-0000-4000-8000-0000000000a1', true);
do $$ declare v uuid; begin
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
    raise exception 'FAIL: a guest gave without an email';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, false, 'not-an-email');
    raise exception 'FAIL: a bad email was taken';
  exception when invalid_parameter_value then null;
  end;
  v := public.start_donation('fd000000-0000-4000-8000-000000000005', 2500, 'GBP', false, false, null, false,
                             'Guest@Example.com', 'My mother', 'GB');
  perform set_config('test.guest_gift', v::text, true);
  assert (select donor_id is null and guest_id = auth.uid() and receipt_email = 'guest@example.com'
                 and in_name_of = 'My mother' and gateway = 'stripe' and country = 'GB'
          from public.donations where id = v), 'guest gift kept under the anonymous login';
  assert (select count(*) from public.donations) = 1, 'the guest sees only their own gift';
  assert (select count(*) from public.payment_gateways) = 0, 'a guest reads no payment settings';
  begin
    update public.donations set status = 'paid' where id = v;
    raise exception 'FAIL: a guest marked a gift paid';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 50000, 'PKR', false, false, null, false, 'g@e.co');
    raise exception 'FAIL: PKR taken while the Pakistani gateway is off';
  exception when invalid_parameter_value then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'ee000000-0000-4000-8000-0000000000a2', true);
do $$ begin
  assert (select count(*) from public.donations) = 0, 'another guest sees nothing';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert (select count(*) from public.donations) = 0, 'a parent sees no guest gift';
end $$;

-- ---------------------------------------------------------------- only the Admin edits funds and payments
do $$ begin
  begin
    perform public.admin_save_fund(null, 'Mine', '', 'heart', '', '{}', '{}', '{}', null, null, false, true);
    raise exception 'FAIL: a parent made a fund';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_archive_fund('fd000000-0000-4000-8000-000000000001', true);
    raise exception 'FAIL: a parent archived a fund';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_order_funds(array['fd000000-0000-4000-8000-000000000009'::uuid]);
    raise exception 'FAIL: a parent reordered funds';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_set_gateway('pk', true, 'live');
    raise exception 'FAIL: a parent turned on a gateway';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_set_route('PK', 'stripe');
    raise exception 'FAIL: a parent changed routing';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_payment_settings();
    raise exception 'FAIL: a parent read payment settings';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.donation_causes set name = 'Hacked' where id = 'fd000000-0000-4000-8000-000000000001';
    raise exception 'FAIL: a parent wrote a fund directly';
  exception when insufficient_privilege then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$ begin
  begin
    perform public.admin_save_fund(null, 'Office fund', '', 'heart', '', '{}', '{}', '{}', null, null, false, true);
    raise exception 'FAIL: the Coordinator made a fund';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.payment_routes) = 0, 'the Coordinator reads no routes';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ declare f uuid; begin
  begin
    perform public.admin_save_fund(null, 'Bad', '', 'rocket', '', '{}', '{}', '{}', null, null, false, true);
    raise exception 'FAIL: an unknown icon';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.admin_save_fund(null, 'Bad', '', 'heart', '', '{"GBP": [10.5]}', '{}', '{}', null, null, false, true);
    raise exception 'FAIL: a part amount in the suggestions';
  exception when invalid_parameter_value then null;
  end;
  f := public.admin_save_fund(null, 'Iftar meals', 'A meal to open the fast', 'meal', 'The Admin''s own line',
                              '{"GBP": [500, 1000], "PKR": [100000, 250000]}', '{GBP,PKR}', '{}', null, null, false, true);
  assert (select sort from public.donation_causes where id = f) = 11, 'a new fund goes last';
  assert (select suggested_amounts -> 'PKR' ->> 1 from public.donation_causes where id = f) = '250000', 'suggestions kept';
  perform public.admin_order_funds(array[f]);
  assert (select sort from public.donation_causes where id = f) = 1, 'moved to the top';
  assert (select sort from public.donation_causes where name = 'Sadaqah Jariyah') = 2, 'the rest follow';
  perform public.admin_archive_fund('fd000000-0000-4000-8000-000000000002', true);
  assert (select archived_at is not null from public.donation_causes where id = 'fd000000-0000-4000-8000-000000000002'),
    'archived';
  perform public.admin_set_gateway('pk', true, 'test');
  perform public.admin_set_route('gb', 'stripe');
  assert (public.admin_payment_settings() -> 'routes' ->> 'GB') = 'stripe', 'route stored in capitals';
  perform public.admin_set_route('GB', null);
  assert (select count(*) from public.payment_routes) = 0, 'route cleared';
  assert (select count(*) from public.audit_log where table_name = 'payment_gateways') >= 1, 'gateway changes audited';
end $$;

-- A parent: archived funds are gone; PKR through the Pakistani gateway, one-off only.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ declare v uuid; c jsonb; begin
  c := public.donation_catalog();
  assert not exists (select 1 from jsonb_array_elements(c -> 'funds') x where x ->> 'name' = 'Build a water well'),
    'an archived fund is not on the Donate page';
  assert (c -> 'funds' -> 0 ->> 'name') = 'Iftar meals', 'the Admin''s order';
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000002', 1000, 'GBP', false);
    raise exception 'FAIL: gave to an archived fund';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.start_donation((select id from public.donation_causes where name = 'Iftar meals'), 1000, 'USD', false);
    raise exception 'FAIL: a currency the fund does not take';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 100000, 'PKR', true);
    raise exception 'FAIL: a monthly PKR gift';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 5000, 'PKR', false);
    raise exception 'FAIL: under Rs 100';
  exception when invalid_parameter_value then null;
  end;
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 250000, 'PKR', false, false, null, true, null, null, 'PK');
  perform set_config('test.pkr_gift', v::text, true);
  assert (select gateway = 'pk' and currency = 'PKR' and not gift_aid from public.donations where id = v),
    'PKR goes to the Pakistani gateway, no Gift Aid';
  begin
    perform public.gateway_donation_session(v, 'pk', 'trk_x');
    raise exception 'FAIL: a donor stored a gateway id';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- the Pakistani gateway's results (service role)
reset role;
set local role service_role;
do $$ declare v uuid := current_setting('test.pkr_gift')::uuid; begin
  perform public.gateway_donation_session(v, 'pk', 'track_123');
  assert public.gateway_donation_result('pk', 'track_999', 'paid', null, 250000, 'PKR') = 'unknown', 'unknown tracker';
  assert public.gateway_donation_result('pk', 'track_123', 'paid', 'ref1', 100, 'PKR') = 'mismatch', 'wrong amount';
  assert (select status from public.donations where id = v) = 'pending', 'a wrong amount is not paid';
  assert public.gateway_donation_result('pk', 'track_123', 'paid', 'ref1', 250000, 'pkr') = 'paid', 'paid';
  assert public.gateway_donation_result('pk', 'track_123', 'paid', 'ref1', 250000, 'PKR') = 'repeat', 'a repeat is ignored';
  assert (select count(*) from public.notifications where kind = 'donation'
            and data ->> 'donation_id' = v::text) = 1, 'one thank-you';
  assert (select receipt_no from public.donations where id = v) like 'RD-%', 'receipt number';
  assert public.gateway_donation_result('pk', 'track_123', 'failed') = 'repeat', 'a late failure does not undo a payment';
  assert public.gateway_donation_result('pk', 'track_123', 'refunded') = 'refunded', 'refund reported';
  assert public.gateway_donation_result('pk', 'track_123', 'paid', 'ref1', 250000, 'PKR') = 'repeat', 'a refund stays';
  assert (select status from public.donations where id = v) = 'refunded', 'refunded';
end $$;

-- Guest Gift Aid needs the details; the Admin sees the guest's gift.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_donation_settings(true, false, '', '1234567');
select set_config('request.jwt.claim.sub', 'ee000000-0000-4000-8000-0000000000a2', true);
do $$ declare v uuid; begin
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, true, 'g2@e.co');
    raise exception 'FAIL: guest Gift Aid without the details';
  exception when invalid_parameter_value then null;
  end;
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, true, 'g2@e.co',
                             null, 'GB', 'Sara Ali', '1 High Street, Leeds', 'ls1 1aa');
  assert (select gift_aid and gift_aid_postcode = 'LS1 1AA' and donor_name = 'Sara Ali' from public.donations where id = v),
    'Gift Aid declaration stored';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  assert (select count(*) from public.donations where guest_id is not null) = 2, 'the Admin sees guest gifts';
end $$;
rollback;
select 'DONATIONS V2 CHECKS PASSED';
