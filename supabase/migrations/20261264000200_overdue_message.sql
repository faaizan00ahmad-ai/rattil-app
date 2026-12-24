-- Office UX pass, part 2 (backlog_ux B-178).
--
-- * Overdue families shows how much failed and since when: overdue_families
--   gains amount_cents, currency and failed_at (the latest failed payment).
-- * "Message" on an overdue family: the office sends the parent a notice
--   (Account, Notices, plus a push), only while the family is overdue.

create or replace view public.overdue_families with (security_invoker = true) as
select f.id as family_id, p.full_name as parent_name, f.country, sub.status, sub.grace_until,
       (select string_agg(s.full_name, ', ' order by s.full_name) from public.students s where s.family_id = f.id) as learners,
       lp.amount_cents, lp.currency, lp.created_at as failed_at
from public.subscriptions sub
join public.families f on f.id = sub.family_id
join public.profiles p on p.id = f.parent_id
left join lateral (select pay.amount_cents, pay.currency, pay.created_at from public.payments pay
                   where pay.subscription_id = sub.id and pay.status = 'failed'
                   order by pay.created_at desc limit 1) lp on true
where sub.status = 'past_due' and private.is_office();

alter table public.notices drop constraint notices_kind_check;
alter table public.notices add constraint notices_kind_check
  check (kind in ('renewal', 'price_change', 'cancellation', 'cancellation_undone',
                  'subscription_ended', 'payment_failed', 'refund', 'office_message'));

create or replace function public.message_overdue_family(p_family_id uuid, p_text text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_text text := btrim(coalesce(p_text, ''));
begin
  if not private.is_office() then
    raise exception 'Only the office can message a family about payment.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.subscriptions where family_id = p_family_id and status = 'past_due') then
    raise exception 'This family is not overdue.' using errcode = 'P0002';
  end if;
  if length(v_text) < 2 or length(v_text) > 500 then
    raise exception 'Write a message of 2 to 500 characters.' using errcode = '22023';
  end if;
  perform private.add_notice(p_family_id, 'office_message', 'office:' || gen_random_uuid(), 'Message from Rattil', v_text);
end $$;
revoke execute on function public.message_overdue_family(uuid, text) from public, anon;
grant execute on function public.message_overdue_family(uuid, text) to authenticated, service_role;
