-- QA-R4-03: a guest (no account) gives once only. A monthly gift needs an
-- account, because only the donor's own account can stop it.
create or replace function private.guest_gift_one_off()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.recurring and new.donor_id is null then
    raise exception 'Monthly gifts need a free account, so you can stop them any time. Give once instead.'
      using errcode = '22023';
  end if;
  return new;
end $$;
revoke all on function private.guest_gift_one_off() from public, anon, authenticated;

create trigger donations_guest_one_off before insert on public.donations
  for each row execute function private.guest_gift_one_off();
