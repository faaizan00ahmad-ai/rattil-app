-- QA-R4-02: a safeguarding lead whose account has ended (or whose profile is
-- gone) is no lead at all.
-- * Only an active account counts as the lead or deputy: an ended lead reads
--   nothing, and a new concern then goes to every active Admin, as if no lead
--   were named (the Admin dashboard asks for one again).
-- * The Admin can name only active staff.
-- * Ending someone's employment takes them off the lead or deputy role; a
--   deputy becomes the lead when the lead leaves.
-- * Ended accounts see no concern rows (the restrictive policy every other
--   table already has; this table came after it).

create or replace function private.safeguarding_lead_ids()
returns uuid[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(p.id), '{}')
  from public.profiles p
  where p.status <> 'inactive'
    and p.id in (nullif(private.setting_text('safeguarding_lead_id'), '')::uuid,
                 nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid)
$$;

create policy "ended accounts see nothing" on public.safeguarding_concerns as restrictive for all to authenticated
  using ((select private.account_active())) with check ((select private.account_active()));

create or replace function public.safeguarding_status()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'lead_named', exists (select 1 from public.profiles
                           where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid
                             and status <> 'inactive'),
    'is_lead', private.is_safeguarding_lead(),
    'lead_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_lead_id'), '') end,
    'deputy_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_deputy_id'), '') end,
    'lead_name', (select full_name from public.profiles
                   where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid and status <> 'inactive'),
    'deputy_name', (select full_name from public.profiles
                     where id = nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid and status <> 'inactive'))
$$;

create or replace function public.admin_set_safeguarding_leads(p_lead_id uuid, p_deputy_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin names the safeguarding lead' using errcode = '42501';
  end if;
  if p_lead_id is null and p_deputy_id is not null then
    raise exception 'Name the lead first' using errcode = '22023';
  end if;
  if p_lead_id is not null and p_lead_id = p_deputy_id then
    raise exception 'The lead and the deputy must be two different people' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(array[p_lead_id, p_deputy_id]) x(id)
             where x.id is not null
               and not exists (select 1 from public.profiles p
                               where p.id = x.id and p.role in ('admin', 'coordinator', 'qc', 'teacher')
                                 and p.status <> 'inactive')) then
    raise exception 'The lead and deputy must be current staff (Admin, Coordinator, QC or Teacher)' using errcode = '22023';
  end if;
  perform set_config('rattil.safeguarding_rpc', 'on', true);
  update public.app_settings set value = coalesce(to_jsonb(p_lead_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_lead_id';
  update public.app_settings set value = coalesce(to_jsonb(p_deputy_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_deputy_id';
  perform set_config('rattil.safeguarding_rpc', 'off', true);
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'app_settings', 'safeguarding_leads', 'UPDATE',
          jsonb_build_object('lead_id', p_lead_id, 'deputy_id', p_deputy_id));
end $$;

-- Ending employment also takes the person off the safeguarding role.
create or replace function private.drop_ended_safeguarding_lead()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_lead text := nullif(private.setting_text('safeguarding_lead_id'), '');
  v_deputy text := nullif(private.setting_text('safeguarding_deputy_id'), '');
begin
  if new.status = 'inactive' and old.status is distinct from 'inactive'
     and new.id::text in (coalesce(v_lead, ''), coalesce(v_deputy, '')) then
    perform set_config('rattil.safeguarding_rpc', 'on', true);
    if new.id::text = v_lead then
      -- The deputy steps up; with no deputy, nobody is named and the Admins are asked.
      update public.app_settings set value = coalesce(to_jsonb(v_deputy), 'null'::jsonb), updated_at = now()
       where key = 'safeguarding_lead_id';
    end if;
    update public.app_settings set value = 'null'::jsonb, updated_at = now() where key = 'safeguarding_deputy_id';
    perform set_config('rattil.safeguarding_rpc', 'off', true);
    perform private.notify(p.id, 'safeguarding',
                           case when new.id::text = v_lead and v_deputy is null
                                then 'Name a safeguarding lead in Settings.'
                                else 'Check the safeguarding lead in Settings.' end,
                           'The person named left the academy.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status <> 'inactive' and p.id <> new.id;
  end if;
  return new;
end $$;

create trigger profiles_drop_ended_safeguarding_lead after update of status on public.profiles
  for each row execute function private.drop_ended_safeguarding_lead();

revoke all on function public.safeguarding_status() from public, anon;
grant execute on function public.safeguarding_status() to authenticated;
revoke all on function public.admin_set_safeguarding_leads(uuid, uuid) from public, anon;
grant execute on function public.admin_set_safeguarding_leads(uuid, uuid) to authenticated;
revoke all on function private.drop_ended_safeguarding_lead() from public, anon, authenticated;
