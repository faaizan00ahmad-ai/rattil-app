-- Donations v2: a proper Donate page, guests, the Admin's funds and payment
-- settings, and a Pakistani gateway next to Stripe.
--
-- 1. Funds (donation_causes) get an icon, a short impact line set by the
--    Admin, suggested amounts per currency, which currencies and gateways
--    each fund takes, an order and archiving. The owner's default funds are
--    added once, only where no fund exists yet (private.seed_default_funds).
-- 2. Guests give without an account: the app signs them in anonymously
--    (Supabase "Anonymous sign-ins") only at the moment of payment. An
--    anonymous login gets NO profile (handle_new_user skips it), so the gift
--    stores guest_id = auth.uid() instead of donor_id, and the guest sees
--    only that gift. Guests must give an email for the receipt, and their
--    Gift Aid details when Gift Aid is ticked.
-- 3. The fund list and payment options are read through donation_catalog(),
--    which guests (anon) may call, like companion_settings(). It holds no
--    gifts and no payment keys.
-- 4. Gateways: 'stripe' (GBP, EUR, USD, CAD; unchanged) and 'pk' (PKR, the
--    Pakistani gateway). The currency decides the gateway: PKR -> pk, every
--    other currency -> stripe. payment_routes lets the Admin choose, per
--    country, which gateway (and so which currency) the Donate page starts
--    with. Keys are never in the database: they are Edge Function secrets,
--    and the Admin sees only "Key set / not set" from the payment-status
--    function.
-- 5. Gifts through pk are one-off only (monthly PKR gifts are not offered).
--    Their result comes from the pk-webhook function (service role) through
--    gateway_donation_result(); a repeat changes nothing, and a paid amount
--    that is not the gift's amount is not marked paid.

-- ---------------------------------------------------------------- guests have no profile
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- Anonymous sign-ins (guest donors) are not people in the academy.
  if coalesce((to_jsonb(new) ->> 'is_anonymous')::boolean, false) then
    return new;
  end if;
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- ---------------------------------------------------------------- gateways
create table public.payment_gateways (
  id text primary key check (id in ('stripe', 'pk')),
  name text not null,
  currencies text[] not null,
  enabled boolean not null default false,
  mode text not null default 'test' check (mode in ('test', 'live')),
  updated_at timestamptz not null default now()
);
insert into public.payment_gateways (id, name, currencies, enabled, mode) values
  ('stripe', 'Stripe', '{GBP,EUR,USD,CAD}', true, 'test'),
  ('pk', 'Safepay (Pakistan)', '{PKR}', false, 'test')
on conflict (id) do nothing;

-- The Admin's choice of gateway per country (ISO code). Without a row:
-- Pakistan uses pk, every other country Stripe.
create table public.payment_routes (
  country text primary key check (country ~ '^[A-Z]{2}$'),
  gateway text not null references public.payment_gateways (id),
  updated_at timestamptz not null default now()
);

alter table public.payment_gateways enable row level security;
alter table public.payment_routes enable row level security;
create policy "admin reads gateways" on public.payment_gateways for select to authenticated using (private.is_admin());
create policy "admin reads routes" on public.payment_routes for select to authenticated using (private.is_admin());
revoke all on public.payment_gateways, public.payment_routes from anon;
revoke insert, update, delete on public.payment_gateways, public.payment_routes from authenticated;

create trigger audit_payment_gateways after insert or update or delete on public.payment_gateways
  for each row execute function private.audit();
create trigger audit_payment_routes after insert or update or delete on public.payment_routes
  for each row execute function private.audit();

create or replace function private.gateway_for_currency(p_currency text)
returns text language sql immutable set search_path = '' as $$
  select case when p_currency = 'PKR' then 'pk' else 'stripe' end
$$;

create or replace function private.gateway_on(p_id text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select enabled from public.payment_gateways where id = p_id), false)
$$;

-- ---------------------------------------------------------------- funds
alter table public.donation_causes
  add column icon text not null default 'heart'
    check (icon in ('heart', 'hands', 'well', 'mosque', 'meal', 'water', 'quran', 'student', 'teacher', 'coins', 'star')),
  add column impact_line text not null default '' check (length(impact_line) <= 120),
  add column suggested_amounts jsonb not null default '{}'::jsonb check (jsonb_typeof(suggested_amounts) = 'object'),
  add column currencies text[] not null default '{}' check (currencies <@ array['GBP', 'EUR', 'USD', 'CAD', 'PKR']),
  add column gateways text[] not null default '{}' check (gateways <@ array['stripe', 'pk']),
  add column archived_at timestamptz;

-- Donors see open, not archived funds while donations are on (Zakat only
-- with the Zakat policy); the Admin sees all.
create or replace function private.fund_open(c public.donation_causes)
returns boolean language sql stable security definer set search_path = '' as $$
  select c.active and c.archived_at is null and private.donations_on() and (not c.is_zakat or private.zakat_on())
$$;

drop policy "see causes" on public.donation_causes;
create policy "see causes" on public.donation_causes for select to authenticated
  using (private.is_admin() or private.fund_open(donation_causes));

create or replace function public.donation_cause_progress()
returns table (cause_id uuid, raised_cents bigint, gifts bigint)
language sql stable security definer set search_path = '' as $$
  select c.id,
         coalesce(sum(d.amount_cents) filter (where d.currency = c.currency), 0),
         count(d.id)
  from public.donation_causes c
  left join public.donations d on d.cause_id = c.id and d.status = 'paid'
  where private.is_admin() or private.fund_open(c)
  group by c.id
$$;

-- The owner's default funds (in this order), only while no fund exists.
-- Short, factual lines; amounts and impact lines are left to the Admin.
create or replace function private.seed_default_funds()
returns void language sql security definer set search_path = '' as $$
  insert into public.donation_causes (id, name, description, icon, is_zakat, sort)
  select v.id::uuid, v.name, v.line, v.icon, v.zakat, v.sort
  from (values
    ('fd000000-0000-4000-8000-000000000001', 'Sadaqah Jariyah', 'Ongoing charity', 'hands', false, 1),
    ('fd000000-0000-4000-8000-000000000002', 'Build a water well', 'Help build a water well', 'well', false, 2),
    ('fd000000-0000-4000-8000-000000000003', 'Masjid', 'Support a masjid', 'mosque', false, 3),
    ('fd000000-0000-4000-8000-000000000004', 'Feed the poor', 'Give a meal to someone in need', 'meal', false, 4),
    ('fd000000-0000-4000-8000-000000000005', 'Give water', 'Clean water for a family', 'water', false, 5),
    ('fd000000-0000-4000-8000-000000000006', 'Gift a Quran', 'A copy of the Quran for someone', 'quran', false, 6),
    ('fd000000-0000-4000-8000-000000000007', 'Sponsor a student', 'A student''s Quran learning', 'student', false, 7),
    ('fd000000-0000-4000-8000-000000000008', 'Help teach the Quran', 'Support teachers and the academy', 'teacher', false, 8),
    ('fd000000-0000-4000-8000-000000000009', 'General Sadaqah', 'Used where it is needed most', 'heart', false, 9),
    ('fd000000-0000-4000-8000-000000000010', 'Zakat', 'Kept apart, given only to those eligible', 'coins', true, 10)
  ) as v (id, name, line, icon, zakat, sort)
  where not exists (select 1 from public.donation_causes)
$$;
revoke execute on function private.seed_default_funds() from public, anon, authenticated;
do $$ begin perform private.seed_default_funds(); end $$;

-- ---------------------------------------------------------------- gifts
alter table public.donations
  add column gateway text not null default 'stripe' check (gateway in ('stripe', 'pk')),
  -- The gateway's own id for the checkout (Safepay: the tracker).
  add column provider_ref text,
  add column provider_payment_ref text,
  add column provider_status text,
  -- A guest's anonymous login (no profile); donor_id stays null.
  add column guest_id uuid,
  add column receipt_email text check (receipt_email is null or (length(receipt_email) <= 254 and receipt_email like '%_@_%')),
  add column in_name_of text check (in_name_of is null or length(in_name_of) <= 80),
  add column country text check (country is null or country ~ '^[A-Z]{2}$'),
  add column gift_aid_name text check (gift_aid_name is null or length(gift_aid_name) <= 120),
  add column gift_aid_address text check (gift_aid_address is null or length(gift_aid_address) <= 300),
  add column gift_aid_postcode text check (gift_aid_postcode is null or length(gift_aid_postcode) <= 12);
create unique index donations_provider_ref_idx on public.donations (gateway, provider_ref) where provider_ref is not null;
create index donations_guest_idx on public.donations (guest_id) where guest_id is not null;

-- Rupee gifts are larger numbers: Rs 100 to Rs 1,000,000.
alter table public.donations drop constraint donations_amount_cents_check;
alter table public.donations add constraint donations_amount_cents_check check (
  case when currency::text = 'PKR' then amount_cents between 10000 and 100000000
       else amount_cents between 100 and 1000000 end);
alter table public.donations add constraint donations_pk_is_pkr check ((gateway = 'pk') = (currency::text = 'PKR'));
alter table public.donations add constraint donations_pk_one_off check (gateway <> 'pk' or not recurring);

drop policy "donor or admin sees donations" on public.donations;
create policy "donor or admin sees donations" on public.donations for select to authenticated
  using (donor_id = (select auth.uid()) or guest_id = (select auth.uid()) or private.is_admin());

-- ---------------------------------------------------------------- the Donate page's data (guests too)
create or replace function public.donation_catalog()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'settings', jsonb_build_object(
      'enabled', private.donations_on(),
      'zakat_enabled', private.zakat_on(),
      'zakat_switch', private.zakat_on(),
      'zakat_policy', case when private.zakat_on() then private.setting_text('donations_zakat_policy') else '' end,
      'charity_number', private.setting_text('charity_number')),
    'funds', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name, 'description', c.description, 'icon', c.icon,
               'impact_line', c.impact_line, 'suggested_amounts', c.suggested_amounts,
               'currencies', to_jsonb(c.currencies), 'gateways', to_jsonb(c.gateways),
               'target_cents', c.target_cents, 'currency', c.currency, 'is_zakat', c.is_zakat,
               'active', c.active, 'sort', c.sort,
               'raised_cents', (select coalesce(sum(d.amount_cents), 0) from public.donations d
                                 where d.cause_id = c.id and d.status = 'paid' and d.currency = c.currency))
             order by c.sort, c.name)
      from public.donation_causes c where private.fund_open(c)), '[]'::jsonb),
    'gateways', (select jsonb_object_agg(g.id, g.enabled) from public.payment_gateways g),
    'routes', coalesce((select jsonb_object_agg(r.country, r.gateway) from public.payment_routes r), '{}'::jsonb))
$$;

-- ---------------------------------------------------------------- giving
drop function public.start_donation(uuid, int, text, boolean, boolean, text, boolean);
create function public.start_donation(
  p_cause_id uuid, p_amount_cents int, p_currency text, p_recurring boolean,
  p_anonymous boolean default false, p_message text default null, p_gift_aid boolean default false,
  p_email text default null, p_in_name_of text default null, p_country text default null,
  p_gift_aid_name text default null, p_gift_aid_address text default null, p_gift_aid_postcode text default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_cause public.donation_causes;
  v_id uuid;
  v_guest boolean;
  v_gateway text;
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_gift_aid boolean;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  v_guest := not exists (select 1 from public.profiles where id = auth.uid());
  if not private.donations_on() then
    raise exception 'Donations are turned off' using errcode = '42501';
  end if;
  if private.my_role() = 'learner' then
    raise exception 'Ask a parent to give' using errcode = '42501';
  end if;
  select * into v_cause from public.donation_causes where id = p_cause_id;
  if v_cause.id is null or not private.fund_open(v_cause) then
    raise exception 'This cause is not open for gifts' using errcode = '22023';
  end if;
  if p_currency is null or p_currency not in ('GBP', 'EUR', 'USD', 'CAD', 'PKR') then
    raise exception 'Choose a currency' using errcode = '22023';
  end if;
  v_gateway := private.gateway_for_currency(p_currency);
  if not private.gateway_on(v_gateway)
     or (cardinality(v_cause.currencies) > 0 and not p_currency = any (v_cause.currencies))
     or (cardinality(v_cause.gateways) > 0 and not v_gateway = any (v_cause.gateways)) then
    raise exception 'Gifts in % are not open for this cause', p_currency using errcode = '22023';
  end if;
  if coalesce(p_recurring, false) and v_gateway = 'pk' then
    raise exception 'Monthly gifts in PKR are not available yet. Give once instead.' using errcode = '22023';
  end if;
  if p_currency = 'PKR' then
    if p_amount_cents is null or p_amount_cents < 10000 or p_amount_cents > 100000000 then
      raise exception 'Give between Rs 100 and Rs 1,000,000' using errcode = '22023';
    end if;
  elsif p_amount_cents is null or p_amount_cents < 100 or p_amount_cents > 1000000 then
    raise exception 'Give between 1 and 10,000' using errcode = '22023';
  end if;
  if length(coalesce(p_message, '')) > 500 then
    raise exception 'Keep the message under 500 letters' using errcode = '22023';
  end if;
  if length(coalesce(p_in_name_of, '')) > 80 then
    raise exception 'Keep the name under 80 letters' using errcode = '22023';
  end if;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Check the email address' using errcode = '22023';
  end if;
  if v_guest and v_email is null then
    raise exception 'Enter your email for the receipt' using errcode = '22023';
  end if;
  -- Gift Aid only exists with a charity number, and only in pounds.
  v_gift_aid := coalesce(p_gift_aid, false) and p_currency = 'GBP' and length(private.setting_text('charity_number')) > 0;
  if v_gift_aid and v_guest and (length(trim(coalesce(p_gift_aid_name, ''))) = 0
       or length(trim(coalesce(p_gift_aid_address, ''))) = 0 or length(trim(coalesce(p_gift_aid_postcode, ''))) = 0) then
    raise exception 'Gift Aid needs your full name, home address and postcode' using errcode = '22023';
  end if;
  insert into public.donations (donor_id, guest_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid, gateway, receipt_email, in_name_of, country,
                                gift_aid_name, gift_aid_address, gift_aid_postcode)
  values (case when v_guest then null else auth.uid() end,
          case when v_guest then auth.uid() end,
          coalesce((select full_name from public.profiles where id = auth.uid()),
                   case when v_gift_aid then trim(p_gift_aid_name) end, ''),
          v_cause.id, case when v_cause.is_zakat then 'zakat' else 'general' end, p_amount_cents,
          p_currency::public.currency, coalesce(p_recurring, false), coalesce(p_anonymous, false),
          nullif(trim(coalesce(p_message, '')), ''), v_gift_aid, v_gateway, v_email,
          nullif(trim(coalesce(p_in_name_of, '')), ''),
          case when upper(coalesce(p_country, '')) ~ '^[A-Z]{2}$' then upper(p_country) end,
          case when v_gift_aid then nullif(trim(coalesce(p_gift_aid_name, '')), '') end,
          case when v_gift_aid then nullif(trim(coalesce(p_gift_aid_address, '')), '') end,
          case when v_gift_aid then nullif(upper(trim(coalesce(p_gift_aid_postcode, ''))), '') end)
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- gateway results (service role)
-- The checkout was made: store the gateway's id for it.
create or replace function public.gateway_donation_session(p_donation_id uuid, p_gateway text, p_ref text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.donations set provider_ref = p_ref, provider_status = 'created'
   where id = p_donation_id and gateway = p_gateway and status = 'pending';
  if not found then
    raise exception 'no pending % gift %', p_gateway, p_donation_id using errcode = 'P0002';
  end if;
end $$;

-- What the gateway reported (after the webhook's signature was checked).
-- p_status: paid, failed, refunded, or anything else (kept as is, pending).
-- Returns: paid, failed, refunded, pending, repeat, mismatch or unknown.
create or replace function public.gateway_donation_result(
  p_gateway text, p_ref text, p_status text, p_payment_ref text default null,
  p_amount_cents int default null, p_currency text default null
) returns text language plpgsql security definer set search_path = '' as $$
declare v public.donations;
begin
  select * into v from public.donations where gateway = p_gateway and provider_ref = p_ref for update;
  if v.id is null then
    return 'unknown';
  end if;
  if p_status = 'paid' then
    if v.status in ('paid', 'refunded') then
      return 'repeat';
    end if;
    if p_amount_cents is distinct from v.amount_cents or upper(coalesce(p_currency, '')) <> v.currency::text then
      update public.donations set provider_status = 'amount_mismatch' where id = v.id;
      return 'mismatch';
    end if;
    update public.donations set status = 'paid', paid_at = now(), receipt_no = private.next_receipt_no(),
           provider_payment_ref = coalesce(p_payment_ref, provider_payment_ref), provider_status = 'paid'
     where id = v.id;
    if v.donor_id is not null then
      perform private.notify(v.donor_id, 'donation', 'Thank you for your gift',
        'Your receipt is in Account, My donations.', jsonb_build_object('donation_id', v.id));
    end if;
    return 'paid';
  elsif p_status = 'failed' then
    if v.status <> 'pending' then
      return 'repeat';
    end if;
    update public.donations set status = 'failed', provider_status = 'failed' where id = v.id;
    return 'failed';
  elsif p_status = 'refunded' then
    if v.status <> 'paid' then
      return 'repeat';
    end if;
    update public.donations set status = 'refunded', provider_status = 'refunded' where id = v.id;
    return 'refunded';
  end if;
  update public.donations set provider_status = left(coalesce(p_status, ''), 40) where id = v.id and status = 'pending';
  return 'pending';
end $$;

-- ---------------------------------------------------------------- the Admin: funds
create or replace function private.check_fund_options(p_icon text, p_suggested jsonb, p_currencies text[], p_gateways text[])
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_icon not in ('heart', 'hands', 'well', 'mosque', 'meal', 'water', 'quran', 'student', 'teacher', 'coins', 'star') then
    raise exception 'Choose an icon from the list' using errcode = '22023';
  end if;
  if not coalesce(p_currencies, '{}') <@ array['GBP', 'EUR', 'USD', 'CAD', 'PKR']
     or not coalesce(p_gateways, '{}') <@ array['stripe', 'pk'] then
    raise exception 'Unknown currency or gateway' using errcode = '22023';
  end if;
  if p_suggested is not null and (jsonb_typeof(p_suggested) <> 'object' or exists (
       select 1 from jsonb_each(p_suggested) e
        where e.key not in ('GBP', 'EUR', 'USD', 'CAD', 'PKR') or jsonb_typeof(e.value) <> 'array'
           or jsonb_array_length(e.value) > 6
           or exists (select 1 from jsonb_array_elements(e.value) a
                       where jsonb_typeof(a) <> 'number' or (a #>> '{}')::numeric <= 0
                          or (a #>> '{}')::numeric <> trunc((a #>> '{}')::numeric)))) then
    raise exception 'Suggested amounts are up to 6 whole amounts per currency' using errcode = '22023';
  end if;
end $$;

create or replace function public.admin_save_fund(
  p_id uuid, p_name text, p_description text, p_icon text, p_impact_line text, p_suggested_amounts jsonb,
  p_currencies text[], p_gateways text[], p_target_cents int, p_currency text, p_is_zakat boolean, p_active boolean
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Give the fund a name' using errcode = '22023';
  end if;
  if length(coalesce(p_impact_line, '')) > 120 then
    raise exception 'Keep the impact line under 120 letters' using errcode = '22023';
  end if;
  if p_target_cents is not null and p_currency is null then
    raise exception 'A target needs a currency' using errcode = '22023';
  end if;
  perform private.check_fund_options(coalesce(p_icon, 'heart'), p_suggested_amounts, p_currencies, p_gateways);
  if p_id is null then
    insert into public.donation_causes (name, description, icon, impact_line, suggested_amounts, currencies, gateways,
                                        target_cents, currency, is_zakat, active, sort)
    values (trim(p_name), trim(coalesce(p_description, '')), coalesce(p_icon, 'heart'), trim(coalesce(p_impact_line, '')),
            coalesce(p_suggested_amounts, '{}'), coalesce(p_currencies, '{}'), coalesce(p_gateways, '{}'),
            p_target_cents, p_currency::public.currency, coalesce(p_is_zakat, false), coalesce(p_active, true),
            coalesce((select max(sort) from public.donation_causes), 0) + 1)
    returning id into v_id;
  else
    if exists (select 1 from public.donation_causes c where c.id = p_id and c.is_zakat <> coalesce(p_is_zakat, false))
       and exists (select 1 from public.donations d where d.cause_id = p_id) then
      raise exception 'This fund already has gifts; make a new fund instead of changing Zakat' using errcode = '22023';
    end if;
    update public.donation_causes set
      name = trim(p_name), description = trim(coalesce(p_description, '')), icon = coalesce(p_icon, 'heart'),
      impact_line = trim(coalesce(p_impact_line, '')), suggested_amounts = coalesce(p_suggested_amounts, '{}'),
      currencies = coalesce(p_currencies, '{}'), gateways = coalesce(p_gateways, '{}'),
      target_cents = p_target_cents, currency = p_currency::public.currency,
      is_zakat = coalesce(p_is_zakat, false), active = coalesce(p_active, true)
    where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'No such fund' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end $$;

-- Archived funds leave the Donate page; their gifts and totals stay.
create or replace function public.admin_archive_fund(p_id uuid, p_archived boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  update public.donation_causes set
    archived_at = case when p_archived then coalesce(archived_at, now()) end
  where id = p_id;
  if not found then
    raise exception 'No such fund' using errcode = 'P0002';
  end if;
end $$;

-- The funds in the order given (others keep their place after them).
create or replace function public.admin_order_funds(p_ids uuid[])
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  with ordered as (
    select c.id, row_number() over (order by coalesce(o.n, 1000000 + c.sort), c.name) as n
    from public.donation_causes c
    left join unnest(p_ids) with ordinality as o (id, n) on o.id = c.id)
  update public.donation_causes c set sort = ordered.n from ordered where ordered.id = c.id;
end $$;

-- ---------------------------------------------------------------- the Admin: payment settings
create or replace function public.admin_payment_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin sees payment settings' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'gateways', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'currencies', to_jsonb(g.currencies),
                                                     'enabled', g.enabled, 'mode', g.mode) order by g.id desc)
                 from public.payment_gateways g),
    'routes', coalesce((select jsonb_object_agg(r.country, r.gateway) from public.payment_routes r), '{}'::jsonb));
end $$;

create or replace function public.admin_set_gateway(p_id text, p_enabled boolean, p_mode text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes payment settings' using errcode = '42501';
  end if;
  if p_mode not in ('test', 'live') then
    raise exception 'Mode is test or live' using errcode = '22023';
  end if;
  update public.payment_gateways set enabled = coalesce(p_enabled, false), mode = p_mode, updated_at = now()
   where id = p_id;
  if not found then
    raise exception 'No such gateway' using errcode = 'P0002';
  end if;
end $$;

-- p_gateway null: back to the default for that country.
create or replace function public.admin_set_route(p_country text, p_gateway text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes payment settings' using errcode = '42501';
  end if;
  if upper(coalesce(p_country, '')) !~ '^[A-Z]{2}$' then
    raise exception 'Use the two-letter country code, for example PK' using errcode = '22023';
  end if;
  if p_gateway is null then
    delete from public.payment_routes where country = upper(p_country);
  else
    insert into public.payment_routes (country, gateway) values (upper(p_country), p_gateway)
    on conflict (country) do update set gateway = excluded.gateway, updated_at = now();
  end if;
end $$;

-- What the payment functions need (service role): which gateways are on and
-- their mode. Never any key.
create or replace function public.gateway_config(p_id text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', g.id, 'enabled', g.enabled, 'mode', g.mode)
  from public.payment_gateways g where g.id = p_id
$$;

-- ---------------------------------------------------------------- grants
revoke execute on function private.gateway_on(text) from public, anon;
revoke execute on function private.fund_open(public.donation_causes) from public, anon;
grant execute on function private.gateway_on(text) to authenticated, service_role;
grant execute on function private.fund_open(public.donation_causes) to authenticated, service_role;

-- Guests read the Donate page (like companion_settings): no gifts, no keys.
revoke execute on function public.donation_catalog() from public;
grant execute on function public.donation_catalog() to anon, authenticated, service_role;

revoke execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean, text, text, text, text, text, text)
  from public, anon;
grant execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean, text, text, text, text, text, text)
  to authenticated, service_role;

revoke execute on function public.admin_save_fund(uuid, text, text, text, text, jsonb, text[], text[], int, text, boolean, boolean)
  from public, anon;
revoke execute on function public.admin_archive_fund(uuid, boolean) from public, anon;
revoke execute on function public.admin_order_funds(uuid[]) from public, anon;
revoke execute on function public.admin_payment_settings() from public, anon;
revoke execute on function public.admin_set_gateway(text, boolean, text) from public, anon;
revoke execute on function public.admin_set_route(text, text) from public, anon;
grant execute on function public.admin_save_fund(uuid, text, text, text, text, jsonb, text[], text[], int, text, boolean, boolean)
  to authenticated, service_role;
grant execute on function public.admin_archive_fund(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_order_funds(uuid[]) to authenticated, service_role;
grant execute on function public.admin_payment_settings() to authenticated, service_role;
grant execute on function public.admin_set_gateway(text, boolean, text) to authenticated, service_role;
grant execute on function public.admin_set_route(text, text) to authenticated, service_role;

revoke execute on function public.gateway_donation_session(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.gateway_donation_result(text, text, text, text, int, text) from public, anon, authenticated;
revoke execute on function public.gateway_config(text) from public, anon, authenticated;
grant execute on function public.gateway_donation_session(uuid, text, text) to service_role;
grant execute on function public.gateway_donation_result(text, text, text, text, int, text) to service_role;
grant execute on function public.gateway_config(text) to service_role;
