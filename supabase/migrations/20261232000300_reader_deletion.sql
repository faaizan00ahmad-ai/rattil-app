-- B-072 (QV-01): free reading accounts can be deleted from the app.
--
-- The delete-account Edge Function now accepts parents and readers. For a
-- reader it calls erase_reader, then deletes the login. Bookmarks and the
-- reading place go (they also cascade with the profile). Gifts stay, as the
-- academy must keep money records, but anonymised: donor_id becomes null
-- (the foreign key does that when the profile goes) and the name and message
-- the donor typed are cleared here. A parent's gifts are anonymised the same
-- way.

-- Gifts: keep the amount, cause, fund, dates and Stripe ids; drop who gave.
create or replace function private.anonymise_gifts(p_user_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.donations set donor_name = '', message = null, anonymous = true
   where donor_id = p_user_id
$$;
revoke execute on function private.anonymise_gifts(uuid) from public, anon, authenticated;

-- The reader's own data. Called by the delete-account Edge Function (service
-- role) just before it deletes the login.
create or replace function public.erase_reader(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) is distinct from 'reader' then
    raise exception 'only free reading accounts are erased here' using errcode = '42501';
  end if;
  delete from public.reader_bookmarks where user_id = p_user_id;
  delete from public.reader_progress where user_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
  delete from public.private_contacts where user_id = p_user_id;
  perform private.anonymise_gifts(p_user_id);
end $$;
revoke execute on function public.erase_reader(uuid) from public, anon, authenticated;
grant execute on function public.erase_reader(uuid) to service_role;

-- As in 20261220000800_notifications_privacy, and gifts are anonymised.
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) <> 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;
  delete from public.chat_messages where sender_id = p_user_id;
  delete from public.families where parent_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
  perform private.anonymise_gifts(p_user_id);
end $$;
revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;
