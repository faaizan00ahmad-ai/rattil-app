-- Donations (B-070).
-- Anyone signed in except learners (children) can give to a cause the Admin
-- set up: one-off or monthly, through Stripe Checkout. The app never sets a
-- donation's status: start_donation() makes a 'pending' row, and only the
-- stripe_donation_* functions (service role, called by stripe-webhook) mark
-- it paid, failed or refunded.
--
-- Settings (app_settings, Admin only, through admin_set_donation_settings):
--   donations_enabled         false until the Admin turns donations on
--   donations_zakat_enabled   Zakat causes are shown only when this is true
--   donations_zakat_policy    ... and a policy text is written
--   charity_number            Gift Aid and "tax receipt" wording only when set
-- Zakat gifts carry fund = 'zakat' and are totalled apart from general gifts.
-- This gate moves to the Modules system (B-068) later; private.donations_on()
-- is the one place to change.

insert into public.app_settings (key, value) values
  ('donations_enabled', 'false'),
  ('donations_zakat_enabled', 'false'),
  ('donations_zakat_policy', '""'),
  ('charity_number', '""')
on conflict (key) do nothing;

-- ---------------------------------------------------------------- helpers
create or replace function private.setting_text(p_key text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select value #>> '{}' from public.app_settings where key = p_key), '')
$$;

create or replace function private.donations_on()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.setting_text('donations_enabled') = 'true', false)
$$;

-- Zakat needs the switch and a written policy.
create or replace function private.zakat_on()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.donations_on()
     and private.setting_text('donations_zakat_enabled') = 'true'
     and length(trim(private.setting_text('donations_zakat_policy'))) > 0
$$;

-- ---------------------------------------------------------------- tables
create table public.donation_causes (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  description text not null default '' check (length(description) <= 1000),
  target_cents int check (target_cents is null or target_cents > 0),
  currency public.currency,
  is_zakat boolean not null default false,
  active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  constraint donation_causes_target_currency check (target_cents is null or currency is not null)
);

create sequence public.donation_receipt_seq;

create table public.donations (
  id uuid primary key default gen_random_uuid(),
  -- Kept when the account is deleted: the academy must keep money records.
  donor_id uuid references public.profiles (id) on delete set null,
  donor_name text not null default '',
  cause_id uuid not null references public.donation_causes (id),
  fund text not null check (fund in ('general', 'zakat')),
  amount_cents int not null check (amount_cents between 100 and 1000000),
  currency public.currency not null,
  recurring boolean not null default false,
  anonymous boolean not null default false,
  message text check (message is null or length(message) <= 500),
  gift_aid boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'paid', 'failed', 'refunded')),
  -- For a monthly gift, each later month is a new row with the same
  -- subscription and parent_id = the first gift.
  parent_id uuid references public.donations (id),
  stripe_session_id text unique,
  stripe_subscription_id text,
  stripe_invoice_id text unique,
  stripe_payment_intent text,
  monthly_ended_at timestamptz,
  receipt_no text unique,
  paid_at timestamptz,
  created_at timestamptz not null default now()
);
create index donations_donor_idx on public.donations (donor_id, created_at desc);
create index donations_cause_idx on public.donations (cause_id);
create index donations_parent_idx on public.donations (parent_id);
create index donations_subscription_idx on public.donations (stripe_subscription_id);

alter table public.donation_causes enable row level security;
alter table public.donations enable row level security;

-- Causes: donors see active ones while donations are on (Zakat ones only
-- with the Zakat policy); the Admin sees all. Writes only through RPCs.
create policy "see causes" on public.donation_causes for select to authenticated
  using (private.is_admin()
         or (active and private.donations_on() and (not is_zakat or private.zakat_on())));

-- Donations: each donor sees their own; the Admin sees all. No direct writes.
create policy "donor or admin sees donations" on public.donations for select to authenticated
  using (donor_id = (select auth.uid()) or private.is_admin());

revoke insert, update, delete on public.donation_causes from anon, authenticated;
revoke insert, update, delete on public.donations from anon, authenticated;
revoke all on public.donation_causes, public.donations from anon;

-- ---------------------------------------------------------------- settings
create or replace function public.donation_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled', private.donations_on(),
    'zakat_enabled', private.zakat_on(),
    'zakat_policy', case when private.zakat_on() or private.is_admin()
                         then private.setting_text('donations_zakat_policy') else '' end,
    'zakat_switch', private.setting_text('donations_zakat_enabled') = 'true',
    'charity_number', private.setting_text('charity_number'))
$$;

create or replace function public.admin_set_donation_settings(
  p_enabled boolean, p_zakat_enabled boolean, p_zakat_policy text, p_charity_number text
) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes donation settings' using errcode = '42501';
  end if;
  if coalesce(p_zakat_enabled, false) and length(trim(coalesce(p_zakat_policy, ''))) = 0 then
    raise exception 'Write the Zakat policy before accepting Zakat' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at) values
    ('donations_enabled', to_jsonb(coalesce(p_enabled, false)), now()),
    ('donations_zakat_enabled', to_jsonb(coalesce(p_zakat_enabled, false)), now()),
    ('donations_zakat_policy', to_jsonb(trim(coalesce(p_zakat_policy, ''))), now()),
    ('charity_number', to_jsonb(trim(coalesce(p_charity_number, ''))), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return public.donation_settings();
end $$;

-- ---------------------------------------------------------------- causes (Admin)
create or replace function public.admin_save_cause(
  p_id uuid, p_name text, p_description text, p_target_cents int, p_currency text,
  p_is_zakat boolean, p_active boolean, p_sort int
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages causes' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Give the cause a name' using errcode = '22023';
  end if;
  if p_target_cents is not null and p_currency is null then
    raise exception 'A target needs a currency' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.donation_causes (name, description, target_cents, currency, is_zakat, active, sort)
    values (trim(p_name), coalesce(p_description, ''), p_target_cents, p_currency::public.currency,
            coalesce(p_is_zakat, false), coalesce(p_active, true), coalesce(p_sort, 0))
    returning id into v_id;
  else
    -- A cause's fund can't change once money was given to it.
    if exists (select 1 from public.donation_causes c where c.id = p_id and c.is_zakat <> coalesce(p_is_zakat, false))
       and exists (select 1 from public.donations d where d.cause_id = p_id) then
      raise exception 'This cause already has gifts; make a new cause instead of changing Zakat' using errcode = '22023';
    end if;
    update public.donation_causes set
      name = trim(p_name), description = coalesce(p_description, ''), target_cents = p_target_cents,
      currency = p_currency::public.currency, is_zakat = coalesce(p_is_zakat, false),
      active = coalesce(p_active, true), sort = coalesce(p_sort, 0)
    where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'No such cause' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end $$;

-- Money raised toward each visible cause, in the cause's target currency.
create or replace function public.donation_cause_progress()
returns table (cause_id uuid, raised_cents bigint, gifts bigint)
language sql stable security definer set search_path = '' as $$
  select c.id,
         coalesce(sum(d.amount_cents) filter (where d.currency = c.currency), 0),
         count(d.id)
  from public.donation_causes c
  left join public.donations d on d.cause_id = c.id and d.status = 'paid'
  where private.is_admin()
     or (c.active and private.donations_on() and (not c.is_zakat or private.zakat_on()))
  group by c.id
$$;

-- ---------------------------------------------------------------- giving
-- Makes the pending gift the create-donation Edge Function charges. Runs as
-- the donor, so every rule here applies to them.
create or replace function public.start_donation(
  p_cause_id uuid, p_amount_cents int, p_currency text, p_recurring boolean,
  p_anonymous boolean default false, p_message text default null, p_gift_aid boolean default false
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_cause public.donation_causes; v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not private.donations_on() then
    raise exception 'Donations are turned off' using errcode = '42501';
  end if;
  if private.my_role() = 'learner' then
    raise exception 'Ask a parent to give' using errcode = '42501';
  end if;
  select * into v_cause from public.donation_causes where id = p_cause_id and active;
  if v_cause.id is null or (v_cause.is_zakat and not private.zakat_on()) then
    raise exception 'This cause is not open for gifts' using errcode = '22023';
  end if;
  if p_amount_cents is null or p_amount_cents < 100 or p_amount_cents > 1000000 then
    raise exception 'Give between 1 and 10,000' using errcode = '22023';
  end if;
  if p_currency is null or p_currency not in ('GBP', 'EUR', 'USD', 'CAD') then
    raise exception 'Choose a currency' using errcode = '22023';
  end if;
  if length(coalesce(p_message, '')) > 500 then
    raise exception 'Keep the message under 500 letters' using errcode = '22023';
  end if;
  insert into public.donations (donor_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid)
  values (auth.uid(), coalesce((select full_name from public.profiles where id = auth.uid()), ''),
          v_cause.id, case when v_cause.is_zakat then 'zakat' else 'general' end, p_amount_cents,
          p_currency::public.currency, coalesce(p_recurring, false), coalesce(p_anonymous, false),
          nullif(trim(coalesce(p_message, '')), ''),
          -- Gift Aid only exists with a charity number, and only in pounds.
          coalesce(p_gift_aid, false) and p_currency = 'GBP' and length(private.setting_text('charity_number')) > 0)
  returning id into v_id;
  return v_id;
end $$;

-- Admin report: paid totals by month, fund and cause. Zakat is its own fund.
create or replace view public.donation_totals with (security_invoker = true) as
select date_trunc('month', d.paid_at)::date as month, d.fund, d.cause_id, c.name as cause_name, d.currency,
       sum(d.amount_cents)::bigint as total_cents, count(*)::int as gifts
from public.donations d
join public.donation_causes c on c.id = d.cause_id
where d.status = 'paid' and private.is_admin()
group by 1, 2, 3, 4, 5;

-- ---------------------------------------------------------------- Stripe (service role only)
create or replace function private.next_receipt_no()
returns text language sql security definer set search_path = '' as $$
  select 'RD-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.donation_receipt_seq')::text, 6, '0')
$$;

create or replace function public.stripe_donation_session(p_donation_id uuid, p_session_id text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.donations set stripe_session_id = p_session_id
   where id = p_donation_id and status = 'pending';
end $$;

-- Checkout finished: the first (or only) gift is paid.
create or replace function public.stripe_donation_completed(
  p_donation_id uuid, p_session_id text, p_subscription_id text, p_payment_intent text,
  p_amount_cents int, p_currency text
) returns void language plpgsql security definer set search_path = '' as $$
declare v public.donations;
begin
  update public.donations set
    status = 'paid', paid_at = now(), receipt_no = private.next_receipt_no(),
    stripe_session_id = coalesce(p_session_id, stripe_session_id),
    stripe_subscription_id = coalesce(p_subscription_id, stripe_subscription_id),
    stripe_payment_intent = coalesce(p_payment_intent, stripe_payment_intent),
    -- What Stripe actually took is the record.
    amount_cents = coalesce(p_amount_cents, amount_cents),
    currency = coalesce(upper(p_currency)::public.currency, currency)
  where id = p_donation_id and status in ('pending', 'failed')
  returning * into v;
  if v.id is null then
    if not exists (select 1 from public.donations where id = p_donation_id) then
      raise exception 'unknown donation %', p_donation_id using errcode = 'P0002';
    end if;
    return; -- already paid: Stripe sent the event twice
  end if;
  if v.donor_id is not null then
    perform private.notify(v.donor_id, 'donation', 'Thank you for your gift',
      'Your receipt is in Account, My donations.', jsonb_build_object('donation_id', v.id));
  end if;
end $$;

-- Checkout closed without paying.
create or replace function public.stripe_donation_failed(p_donation_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.donations set status = 'failed' where id = p_donation_id and status = 'pending'
$$;

-- A later month of a monthly gift. The first invoice (p_first) is already
-- counted by stripe_donation_completed; a repeat of an invoice is ignored.
-- Returns false if the subscription is not a gift we know.
create or replace function public.stripe_donation_renewed(
  p_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text, p_first boolean
) returns boolean language plpgsql security definer set search_path = '' as $$
declare v_first public.donations;
begin
  if p_first then
    return true;
  end if;
  select * into v_first from public.donations
   where stripe_subscription_id = p_subscription_id and parent_id is null
   order by created_at limit 1;
  if v_first.id is null then
    return false;
  end if;
  if exists (select 1 from public.donations where stripe_invoice_id = p_invoice_id) then
    return true;
  end if;
  insert into public.donations (donor_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid, status, parent_id, stripe_subscription_id,
                                stripe_invoice_id, receipt_no, paid_at)
  values (v_first.donor_id, v_first.donor_name, v_first.cause_id, v_first.fund, p_amount_cents,
          upper(p_currency)::public.currency, true, v_first.anonymous, null, v_first.gift_aid, 'paid',
          v_first.id, p_subscription_id, p_invoice_id, private.next_receipt_no(), now());
  return true;
end $$;

-- The monthly gift was stopped (in Stripe, by the donor or the Admin).
create or replace function public.stripe_donation_subscription_ended(p_subscription_id text)
returns void language sql security definer set search_path = '' as $$
  update public.donations set monthly_ended_at = coalesce(monthly_ended_at, now())
   where stripe_subscription_id = p_subscription_id and parent_id is null
$$;

create or replace function public.stripe_donation_refunded(p_payment_intent text)
returns void language sql security definer set search_path = '' as $$
  update public.donations set status = 'refunded'
   where stripe_payment_intent = p_payment_intent and status = 'paid'
$$;

-- ---------------------------------------------------------------- grants
revoke execute on function public.donation_settings() from public, anon;
revoke execute on function public.admin_set_donation_settings(boolean, boolean, text, text) from public, anon;
revoke execute on function public.admin_save_cause(uuid, text, text, int, text, boolean, boolean, int) from public, anon;
revoke execute on function public.donation_cause_progress() from public, anon;
revoke execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean) from public, anon;
grant execute on function public.donation_settings() to authenticated, service_role;
grant execute on function public.admin_set_donation_settings(boolean, boolean, text, text) to authenticated, service_role;
grant execute on function public.admin_save_cause(uuid, text, text, int, text, boolean, boolean, int) to authenticated, service_role;
grant execute on function public.donation_cause_progress() to authenticated, service_role;
grant execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean) to authenticated, service_role;

revoke execute on function public.stripe_donation_session(uuid, text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_completed(uuid, text, text, text, int, text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_failed(uuid) from public, anon, authenticated;
revoke execute on function public.stripe_donation_renewed(text, text, int, text, boolean) from public, anon, authenticated;
revoke execute on function public.stripe_donation_subscription_ended(text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_refunded(text) from public, anon, authenticated;
grant execute on function public.stripe_donation_session(uuid, text) to service_role;
grant execute on function public.stripe_donation_completed(uuid, text, text, text, int, text) to service_role;
grant execute on function public.stripe_donation_failed(uuid) to service_role;
grant execute on function public.stripe_donation_renewed(text, text, int, text, boolean) to service_role;
grant execute on function public.stripe_donation_subscription_ended(text) to service_role;
grant execute on function public.stripe_donation_refunded(text) to service_role;

revoke all on public.donation_totals from anon;
