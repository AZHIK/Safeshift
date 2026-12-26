-- ============================================================================
-- SafeShift — Migration 0214
-- Details staff have checked stay as checked, and documents can be renewed.
--
--   1. Once staff have decided on a driver or vehicle (any status other than
--      pending or rejected), its owner cannot rewrite the checked details or
--      documents directly. Details that were left blank can still be filled
--      in. Photos, availability and location are not affected. Staff with
--      the verify permission, and server functions, are not affected.
--   2. Nobody but staff can add a vehicle or document already marked as
--      checked. (Drivers already had this rule.)
--   3. driver_replace_document: a driver gives a newer version of a document
--      of theirs or of a vehicle they own. The old one is kept as history
--      and staff get a request to check the new one. Before this the app
--      inserted a second current document, which
--      driver_documents_one_current_idx refuses.
--   4. driver_my_documents: the driver's and their vehicles' documents.
--   5. fleet_add_document had the same fault when replacing a document.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1 and 2. Guards. SECURITY INVOKER, so that current_user tells a direct
-- write by an app apart from one made by a SECURITY DEFINER function.
-- ----------------------------------------------------------------------------
create or replace function private.protect_checked_driver_details()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role')
     or coalesce(auth.role(), '') = 'service_role'
     or old.verification_status in ('pending', 'rejected') then
    return new;
  end if;
  if ((old.licence_number is not null and new.licence_number is distinct from old.licence_number)
      or (old.licence_expiry is not null and new.licence_expiry is distinct from old.licence_expiry)
      or (old.licence_country_id is not null and new.licence_country_id is distinct from old.licence_country_id))
     and not public.has_permission('verify_driver') then
    raise exception 'SafeShift has already checked this licence. Replace the document or contact support.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger trg_drivers_protect_checked_details
  before update on public.drivers
  for each row execute function private.protect_checked_driver_details();

create or replace function private.protect_checked_vehicle_details()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_key text;
  v_old jsonb;
  v_new jsonb;
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role')
     or coalesce(auth.role(), '') = 'service_role'
     or old.verification_status in ('pending', 'rejected') then
    return new;
  end if;
  v_old := to_jsonb(old);
  v_new := to_jsonb(new);
  foreach v_key in array array[
    'country_id', 'vehicle_type_id', 'make_id', 'model_id', 'year',
    'registration_number', 'registration_country_id', 'chassis_number',
    'engine_number', 'color', 'capacity_kg', 'capacity_m3', 'dimensions_cm',
    'owner_type', 'owner_profile_id', 'owner_business_account_id', 'owner_fleet_id'
  ] loop
    if v_old ->> v_key is not null
       and v_new -> v_key is distinct from v_old -> v_key
       and not public.has_permission('verify_vehicle') then
      raise exception 'SafeShift has already checked this vehicle. Contact support to change its details.'
        using errcode = '42501';
    end if;
  end loop;
  return new;
end;
$$;

create trigger trg_vehicles_protect_checked_details
  before update on public.vehicles
  for each row execute function private.protect_checked_vehicle_details();

create or replace function private.protect_checked_documents()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_open boolean;
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role')
     or coalesce(auth.role(), '') = 'service_role' then
    return new;
  end if;
  if tg_table_name = 'driver_documents' then
    if public.has_permission('verify_driver') then
      return new;
    end if;
    select d.verification_status in ('pending', 'rejected') into v_open
      from public.drivers d where d.id = old.driver_id;
  else
    if public.has_permission('verify_vehicle') then
      return new;
    end if;
    -- A vehicle can be approved before its driver. Until the driver is too,
    -- the application form still saves the vehicle's papers.
    select v.verification_status in ('pending', 'rejected')
           or exists (select 1 from public.drivers d
                       where d.id = v.owner_profile_id
                         and d.verification_status in ('pending', 'rejected'))
      into v_open
      from public.vehicles v where v.id = old.vehicle_id;
  end if;
  if not coalesce(v_open, false) then
    raise exception 'SafeShift has already checked this document. Replace it with a new one instead.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger trg_driver_documents_protect_checked
  before update on public.driver_documents
  for each row execute function private.protect_checked_documents();
create trigger trg_vehicle_documents_protect_checked
  before update on public.vehicle_documents
  for each row execute function private.protect_checked_documents();

create or replace function private.require_unchecked_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role')
     or coalesce(auth.role(), '') = 'service_role' then
    return new;
  end if;
  if (new.verification_status <> 'pending' or new.verified_at is not null or new.verified_by is not null)
     and not public.has_permission(
       case when tg_table_name = 'driver_documents' then 'verify_driver' else 'verify_vehicle' end) then
    raise exception 'Only SafeShift staff can mark this as checked' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger trg_vehicles_require_unchecked_insert
  before insert on public.vehicles
  for each row execute function private.require_unchecked_insert();
create trigger trg_driver_documents_require_unchecked_insert
  before insert on public.driver_documents
  for each row execute function private.require_unchecked_insert();
create trigger trg_vehicle_documents_require_unchecked_insert
  before insert on public.vehicle_documents
  for each row execute function private.require_unchecked_insert();

revoke all on function private.protect_checked_driver_details() from public, anon, authenticated;
revoke all on function private.protect_checked_vehicle_details() from public, anon, authenticated;
revoke all on function private.protect_checked_documents() from public, anon, authenticated;
revoke all on function private.require_unchecked_insert() from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 3 and 4. The driver's documents.
-- ----------------------------------------------------------------------------

-- The expiry date is asked for as the application form asks: not for the
-- national ID or the vehicle registration card.
create or replace function private.document_expiry_required(p_code text, p_has_expiry boolean)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_has_expiry and p_code not in ('national_id', 'vehicle_registration');
$$;

revoke all on function private.document_expiry_required(text, boolean) from public, anon, authenticated;

create or replace function public.driver_my_documents()
returns table (
  document_id uuid,
  kind text,
  subject_id uuid,
  subject_label text,
  document_type_id uuid,
  code text,
  title text,
  status public.driver_verification_status,
  document_number text,
  issuer text,
  expires_at date,
  expiry_required boolean,
  rejection_reason text
)
language sql
stable
security definer
set search_path = ''
as $$
  select dd.id, 'driver', dd.driver_id, null::text, dt.id, dt.code, dt.name, dd.verification_status,
         dd.document_number, dd.issuer, dd.expires_at,
         private.document_expiry_required(dt.code, dt.has_expiry), dd.rejection_reason
    from public.driver_documents dd
    join public.document_types dt on dt.id = dd.document_type_id
   where dd.driver_id = auth.uid() and dd.is_current
  union all
  select vd.id, 'vehicle', v.id, v.registration_number, dt.id, dt.code, dt.name, vd.verification_status,
         vd.document_number, vd.issuer, vd.expires_at,
         private.document_expiry_required(dt.code, dt.has_expiry), vd.rejection_reason
    from public.vehicles v
    join public.vehicle_documents vd on vd.vehicle_id = v.id and vd.is_current
    join public.document_types dt on dt.id = vd.document_type_id
   where v.owner_profile_id = auth.uid()
   order by 2, 4, 7;
$$;

comment on function public.driver_my_documents() is
  'Current documents of the signed-in driver and of the vehicles they own.';
revoke all on function public.driver_my_documents() from public, anon;
grant execute on function public.driver_my_documents() to authenticated, service_role;

create or replace function public.driver_replace_document(
  p_document uuid,
  p_file_path text,
  p_file_mime_type text,
  p_file_size_bytes bigint,
  p_document_number text,
  p_expires_at date default null,
  p_issuer text default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text;
  v_subject uuid;
  v_type public.document_types;
  v_status public.driver_verification_status;
  v_number text := nullif(btrim(coalesce(p_document_number, '')), '');
  v_issuer text := nullif(btrim(coalesce(p_issuer, '')), '');
  v_type_id uuid;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select 'driver', dd.driver_id, dd.document_type_id, d.verification_status
    into v_kind, v_subject, v_type_id, v_status
    from public.driver_documents dd
    join public.drivers d on d.id = dd.driver_id
   where dd.id = p_document and dd.driver_id = v_uid and dd.is_current
     for update of dd;
  if not found then
    select 'vehicle', vd.vehicle_id, vd.document_type_id, v.verification_status
      into v_kind, v_subject, v_type_id, v_status
      from public.vehicle_documents vd
      join public.vehicles v on v.id = vd.vehicle_id
     where vd.id = p_document and v.owner_profile_id = v_uid and vd.is_current
       for update of vd;
  end if;
  if v_subject is null then
    raise exception 'This document was not found. Refresh and try again.' using errcode = 'P0002';
  end if;

  select * into v_type from public.document_types t where t.id = v_type_id;
  if coalesce(p_file_path, '') not like v_subject::text || '/%' or p_file_path like '%..%' then
    raise exception 'The file is not in this %''s folder', v_kind using errcode = '22023';
  end if;
  if v_number is null then
    raise exception 'Enter the % number', v_type.name using errcode = '22023';
  end if;
  if private.document_expiry_required(v_type.code, v_type.has_expiry) and p_expires_at is null then
    raise exception 'Enter the expiry date of the %', v_type.name using errcode = '22023';
  end if;
  if p_expires_at < current_date then
    raise exception 'This % has already expired', v_type.name using errcode = '22023';
  end if;

  -- The old one steps down first: only one per type may be current.
  if v_kind = 'driver' then
    update public.driver_documents set is_current = false where id = p_document;
    insert into public.driver_documents (
      driver_id, document_type_id, document_number, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status, issuer
    ) values (
      v_subject, v_type.id, v_number, p_expires_at, p_file_path, p_file_mime_type,
      p_file_size_bytes, 'pending', v_issuer
    ) returning id into v_id;
    update public.driver_documents set superseded_by = v_id where id = p_document;
    -- The licence on the driver record follows the document, as in
    -- fleet_add_document.
    if v_type.code = 'driving_licence' then
      update public.drivers
         set licence_number = v_number, licence_expiry = p_expires_at
       where id = v_subject;
    end if;
  else
    update public.vehicle_documents set is_current = false where id = p_document;
    insert into public.vehicle_documents (
      vehicle_id, document_type_id, document_number, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status, issuer
    ) values (
      v_subject, v_type.id, v_number, p_expires_at, p_file_path, p_file_mime_type,
      p_file_size_bytes, 'pending', v_issuer
    ) returning id into v_id;
    update public.vehicle_documents set superseded_by = v_id where id = p_document;
  end if;

  if not exists (
    select 1 from public.verification_requests vr
     where vr.status in ('pending', 'in_review')
       and ((v_kind = 'driver' and vr.driver_id = v_subject) or (v_kind = 'vehicle' and vr.vehicle_id = v_subject))
  ) then
    insert into public.verification_requests (request_type, driver_id, vehicle_id, requested_by, status, priority)
    values (
      case when v_status in ('pending', 'rejected') then v_kind || '_verification' else 'document_renewal' end,
      case when v_kind = 'driver' then v_subject end,
      case when v_kind = 'vehicle' then v_subject end,
      v_uid, 'pending', 'normal');
  end if;

  perform private.audit_admin_change('insert', v_kind || '_documents', v_id, null,
    jsonb_build_object('operation', 'driver_replace_document', 'subject', v_subject,
                       'document_type_id', v_type.id, 'replaces', p_document));
  return v_id;
end;
$$;

comment on function public.driver_replace_document(uuid, text, text, bigint, text, date, text) is
  'Replaces a current document of the signed-in driver, or of a vehicle they own, and asks staff to check the new one.';
revoke all on function public.driver_replace_document(uuid, text, text, bigint, text, date, text) from public, anon;
grant execute on function public.driver_replace_document(uuid, text, text, bigint, text, date, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 5. fleet_add_document (migration 0192): retire the old document first.
-- ----------------------------------------------------------------------------
do $$
declare
  v_def text := pg_get_functiondef(
    'public.fleet_add_document(uuid, text, uuid, uuid, text, text, bigint, text, date, date, text)'::regprocedure);
  v_kind text;
  v_insert text;
  v_retire text;
begin
  foreach v_kind in array array['driver', 'vehicle'] loop
    v_insert := format('    insert into public.%s_documents (', v_kind);
    v_retire := format(
      'set is_current = false, superseded_by = v_id%s     where %s_id = p_subject and document_type_id = p_document_type and is_current and id <> v_id;',
      E'\n', v_kind);
    if position(v_insert in v_def) = 0 or position(v_retire in v_def) = 0 then
      raise exception 'fleet_add_document: expected % statements not found', v_kind;
    end if;
    v_def := replace(v_def, v_retire, 'set superseded_by = v_id where id = v_previous;');
    v_def := replace(v_def, v_insert,
      format('    update public.%s_documents set is_current = false where id = v_previous;%s', v_kind, E'\n') || v_insert);
  end loop;
  execute v_def;
end;
$$;
