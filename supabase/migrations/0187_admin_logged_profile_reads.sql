-- ============================================================================
-- SafeShift — Migration 0187
-- Console reads of personal data that write their access-log rows.
--
-- The row-level policies on profiles, driver_documents, vehicle_documents
-- and driver_locations log every staff read of someone else's data by
-- inserting into data_access_log (migration 0115). A plain table read from
-- the console goes through PostgREST as a GET, which runs in a read-only
-- transaction, so that insert fails and the page fails with "cannot execute
-- INSERT in a read-only transaction". The console therefore reads these
-- tables only through functions, called with POST, that check the
-- permission and write the log row themselves (like admin_profile_summaries,
-- migration 0126). This migration adds the two the console still lacked.
-- ============================================================================

-- One person's account details for the person page.
create or replace function public.admin_profile_detail(p_id uuid)
returns table (
  id uuid,
  full_name text,
  display_name text,
  phone text,
  email text,
  primary_role public.user_role,
  is_active boolean,
  deactivated_at timestamptz,
  deactivation_reason text,
  created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not (p_id = auth.uid() or public.has_permission('view_all_users')) then
    raise exception 'permission denied' using errcode = '42501';
  end if;

  return query
    select p.id, p.full_name, p.display_name, p.phone, p.email, p.primary_role,
           p.is_active, p.deactivated_at, p.deactivation_reason, p.created_at
      from public.profiles p
     where p.id = p_id;

  if found then
    perform public.log_pii_select(p_id, 'profiles', 'phone,email,full_name');
  end if;
end;
$$;

comment on function public.admin_profile_detail(uuid) is
  'Permission-checked profile read for the console person page. Writes a PDPC access-log row for a non-owner read.';

revoke all on function public.admin_profile_detail(uuid) from public, anon;
grant execute on function public.admin_profile_detail(uuid) to authenticated, service_role;

-- Current driver documents to pick from when requesting a registry check.
-- p_include is always returned (the document a page linked to), even when
-- it is older than the newest p_limit.
create or replace function public.admin_driver_document_choices(
  p_limit integer default 200,
  p_include uuid default null
)
returns table (
  id uuid,
  driver_id uuid,
  document_type_id uuid,
  document_number text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_row record;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not public.has_permission('verify_driver') then
    raise exception 'permission denied' using errcode = '42501';
  end if;

  for v_row in
    select x.* from (
      select distinct on (c.doc_id) c.*
        from (
          (select d.id as doc_id, d.driver_id as doc_driver, d.document_type_id as doc_type,
                  d.document_number as doc_number, 0 as pin, d.created_at as doc_created
             from public.driver_documents d
            where d.id = p_include)
          union all
          (select d.id, d.driver_id, d.document_type_id, d.document_number, 1, d.created_at
             from public.driver_documents d
            where d.is_current
            order by d.created_at desc
            limit least(greatest(coalesce(p_limit, 200), 1), 500))
        ) c
       order by c.doc_id, c.pin
    ) x
    order by x.pin, x.doc_created desc
  loop
    perform public.log_pii_select(v_row.doc_driver, 'driver_documents', 'document_number');
    id := v_row.doc_id;
    driver_id := v_row.doc_driver;
    document_type_id := v_row.doc_type;
    document_number := v_row.doc_number;
    return next;
  end loop;
end;
$$;

comment on function public.admin_driver_document_choices(integer, uuid) is
  'Current driver documents for the registry-check picker. Writes a PDPC access-log row per document returned.';

revoke all on function public.admin_driver_document_choices(integer, uuid) from public, anon;
grant execute on function public.admin_driver_document_choices(integer, uuid) to authenticated, service_role;
