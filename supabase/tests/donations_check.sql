-- Checks donations (B-070), on top of supabase/demo_people.sql and
-- supabase/demo_donations.sql. Runs in a transaction and rolls back.
--   donor isolation, Admin-only causes and settings, no direct writes,
--   status changes only through the stripe_* functions (service role),
--   Zakat hidden until switched on with a policy and totalled apart,
--   donations switched off: causes hidden and start_donation refused.
begin;

-- Ahmed (parent) sees the two open causes; Zakat is hidden (no policy yet).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ declare v uuid; begin
  assert (select count(*) from public.donation_causes) = 9, 'parent sees the 9 default funds, not Zakat';
  assert (public.donation_settings() ->> 'enabled')::boolean, 'donations are on in the demo';
  assert not (public.donation_settings() ->> 'zakat_enabled')::boolean, 'Zakat is off';
  v := public.start_donation('fd000000-0000-4000-8000-000000000007', 1000, 'GBP', false, false, 'For a learner', true);
  perform set_config('test.ahmed_gift', v::text, true);
  assert (select status from public.donations where id = v) = 'pending', 'a new gift is pending';
  assert (select fund from public.donations where id = v) = 'general', 'general fund';
  assert not (select gift_aid from public.donations where id = v), 'no Gift Aid without a charity number';
  assert (select donor_name from public.donations where id = v) = 'Ahmed Khan', 'donor name kept for the receipt';
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000010', 1000, 'GBP', false);
    raise exception 'FAIL: gave to Zakat while Zakat is off';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000007', 50, 'GBP', false);
    raise exception 'FAIL: gave under the minimum';
  exception when invalid_parameter_value then null;
  end;
  -- No direct writes, and the donor can't mark a gift paid.
  begin
    insert into public.donations (donor_id, cause_id, fund, amount_cents, currency, status)
    values (auth.uid(), 'fd000000-0000-4000-8000-000000000007', 'general', 1000, 'GBP', 'paid');
    raise exception 'FAIL: wrote a donation directly';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.donations set status = 'paid' where id = v;
    raise exception 'FAIL: marked own gift paid';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.stripe_donation_completed(v, 'cs_x', null, 'pi_x', 1000, 'gbp');
    raise exception 'FAIL: called the webhook handler';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.donation_causes (name) values ('Mine');
    raise exception 'FAIL: parent wrote a cause directly';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_save_cause(null, 'Mine', '', null, null, false, true, 0);
    raise exception 'FAIL: parent made a cause';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_set_donation_settings(false, false, '', '');
    raise exception 'FAIL: parent changed donation settings';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.donation_totals) = 0, 'parent sees no totals';
end $$;

-- Fatima sees none of Ahmed's gifts.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true);
do $$ begin
  assert (select count(*) from public.donations) = 0, 'another donor sees nothing';
end $$;

-- Staff can give; learners (children) can't.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert public.start_donation('fd000000-0000-4000-8000-000000000009', 2500, 'GBP', true) is not null, 'a Teacher gives monthly';
  assert (select count(*) from public.donations) = 1, 'the Teacher sees only her gift';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf
do $$ begin
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
    raise exception 'FAIL: a learner gave';
  exception when insufficient_privilege then null;
  end;
end $$;

-- The Coordinator can't manage causes or settings.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  begin
    perform public.admin_save_cause(null, 'Coordinator cause', '', null, null, false, true, 0);
    raise exception 'FAIL: Coordinator made a cause';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.donations) = 0, 'Coordinator sees no gifts';
end $$;

-- The Admin: Zakat needs a policy; then Zakat shows and a charity number
-- allows Gift Aid.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ declare c uuid; begin
  begin
    perform public.admin_set_donation_settings(true, true, '  ', '');
    raise exception 'FAIL: Zakat on without a policy';
  exception when invalid_parameter_value then null;
  end;
  perform public.admin_set_donation_settings(true, true, 'Zakat goes only to eligible learners.', '1234567');
  assert (public.donation_settings() ->> 'zakat_enabled')::boolean, 'Zakat on';
  c := public.admin_save_cause(null, 'Masjid roof', 'Repairs', 500000, 'GBP', false, true, 4);
  assert (select count(*) from public.donation_causes) = 11, 'Admin sees every cause';
  perform public.admin_save_cause(c, 'Masjid roof', 'Repairs', 500000, 'GBP', false, false, 4);
  assert not (select active from public.donation_causes where id = c), 'Admin closed the cause';
  assert (select count(*) from public.donations) = 2, 'Admin sees every gift';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ declare z uuid; begin
  assert (select count(*) from public.donation_causes) = 10, 'parent now sees Zakat, not the closed cause';
  assert length(public.donation_settings() ->> 'zakat_policy') > 0, 'parent reads the Zakat policy';
  z := public.start_donation('fd000000-0000-4000-8000-000000000010', 5000, 'GBP', false, true, null, true);
  perform set_config('test.ahmed_zakat', z::text, true);
  assert (select fund from public.donations where id = z) = 'zakat', 'Zakat fund';
  assert (select gift_aid from public.donations where id = z), 'Gift Aid with a charity number';
end $$;

-- Stripe (service role) marks gifts paid; repeats change nothing.
reset role;
set local role service_role;
select public.stripe_donation_completed(current_setting('test.ahmed_gift')::uuid, 'cs_1', null, 'pi_1', 1000, 'gbp');
select public.stripe_donation_completed(current_setting('test.ahmed_gift')::uuid, 'cs_1', null, 'pi_1', 1000, 'gbp');
select public.stripe_donation_completed(current_setting('test.ahmed_zakat')::uuid, 'cs_2', null, 'pi_2', 5000, 'gbp');
do $$ begin
  assert (select status from public.donations where id = current_setting('test.ahmed_gift')::uuid) = 'paid', 'paid by the webhook';
  assert (select receipt_no from public.donations where id = current_setting('test.ahmed_gift')::uuid) like 'RD-%', 'receipt number';
  assert (select count(*) from public.notifications
          where user_id = 'd0000000-0000-4000-8000-0000000000a0' and kind = 'donation') = 2, 'one thank-you per gift';
end $$;

-- Monthly gift: the first invoice is not counted twice; later months add a row.
update public.donations set stripe_subscription_id = 'sub_d1', status = 'paid', paid_at = now(), receipt_no = 'RD-T-1'
 where donor_id = 'd0000000-0000-4000-8000-000000000011';
do $$ begin
  assert public.stripe_donation_renewed('sub_d1', 'in_1', 2500, 'gbp', true), 'first invoice handled';
  assert public.stripe_donation_renewed('sub_d1', 'in_2', 2500, 'gbp', false), 'second month handled';
  assert public.stripe_donation_renewed('sub_d1', 'in_2', 2500, 'gbp', false), 'repeat handled';
  assert (select count(*) from public.donations where stripe_subscription_id = 'sub_d1') = 2, 'one row per paid month';
  assert not public.stripe_donation_renewed('sub_family', 'in_3', 8000, 'gbp', false), 'a family subscription is not a gift';
  perform public.stripe_donation_subscription_ended('sub_d1');
  assert (select monthly_ended_at from public.donations where stripe_subscription_id = 'sub_d1' and parent_id is null) is not null,
    'monthly gift stopped';
  perform public.stripe_donation_refunded('pi_2');
  assert (select status from public.donations where id = current_setting('test.ahmed_zakat')::uuid) = 'refunded', 'refund recorded';
  perform public.stripe_donation_completed(current_setting('test.ahmed_zakat')::uuid, 'cs_2', null, 'pi_2', 5000, 'gbp');
  assert (select status from public.donations where id = current_setting('test.ahmed_zakat')::uuid) = 'refunded', 'a repeat does not undo a refund';
end $$;
-- Put the Zakat gift back to paid for the totals below.
update public.donations set status = 'paid' where id = current_setting('test.ahmed_zakat')::uuid;

-- Admin totals: Zakat is its own fund.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  assert (select sum(total_cents) from public.donation_totals where fund = 'zakat') = 5000, 'Zakat total apart';
  assert (select sum(total_cents) from public.donation_totals where fund = 'general') = 1000 + 2500 + 2500, 'general total';
  assert (select raised_cents from public.donation_cause_progress()
          where cause_id = 'fd000000-0000-4000-8000-000000000007') = 1000, 'progress toward the target';
  -- Donations off: causes hidden, giving refused.
  perform public.admin_set_donation_settings(false, true, 'Zakat goes only to eligible learners.', '1234567');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  assert (select count(*) from public.donation_causes) = 0, 'no causes while off';
  assert not (public.donation_settings() ->> 'zakat_enabled')::boolean, 'Zakat off with donations off';
  assert (select count(*) from public.donations) = 2, 'past gifts and receipts stay visible';
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
    raise exception 'FAIL: gave while donations are off';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Not signed in: nothing.
reset role;
set local role anon;
do $$ begin
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
    raise exception 'FAIL: anon gave';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;
select 'DONATIONS CHECKS PASSED';
