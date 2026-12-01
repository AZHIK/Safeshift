-- ============================================================================
-- SafeShift — Migration 0192
-- One standard for driver and vehicle data, however they join.
--
-- A driver who signs up in the driver app and a driver added by a fleet
-- owner give the same details and the same documents; so do their vehicles.
-- The standard is the document catalogue (document_types): every active
-- type that applies to drivers (or vehicles) in the country and is marked
-- required must be on file, current, not rejected and not expired.
--
--   * document_requirements(kind, country): the catalogue for a form, used by
--     the driver app and the console alike.
--   * Documents record their issuer (e.g. the insurance company), which the
--     driver app already asked for but could not store.
--   * fleet_add_document requires the document number, and the expiry date
--     for types that expire, as the driver app does.
--   * fleet_document_checklist: what is on file and what is missing.
--   * admin_approve_verification refuses a driver or vehicle with a missing
--     or expired required document, so neither path can skip one.
-- ============================================================================

alter table public.driver_documents add column if not exists issuer text;
alter table public.vehicle_documents add column if not exists issuer text;

comment on column public.driver_documents.issuer is 'Who issued the document (an authority or company), when the form asks for it.';
comment on column public.vehicle_documents.issuer is 'Who issued the document, e.g. the insurance company for an insurance certificate.';

-- The catalogue a driver or vehicle form must collect, for a country.
create or replace function public.document_requirements(p_kind text, p_country uuid)
returns table (id uuid, code text, name text, description text, is_required boolean, has_expiry boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select dt.id, dt.code, dt.name, dt.description, dt.is_required, dt.has_expiry
    from public.document_types dt
   where dt.is_active
     and p_kind in ('driver', 'vehicle')
     and dt.applies_to in (p_kind, 'both')
     and (dt.country_id is null or dt.country_id = p_country)
   order by dt.is_required desc, dt.name;
$$;

revoke all on function public.document_requirements(text, uuid) from public, anon;
grant execute on function public.document_requirements(text, uuid) to authenticated;

-- Required catalogue documents a driver or vehicle does not have on file
-- (current, not rejected, not expired), by name.
create or replace function private.missing_required_documents(p_kind text, p_subject uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(r.name order by r.name), '{}')
    from public.document_requirements(
           p_kind,
           case p_kind
             when 'driver' then (select d.country_id from public.drivers d where d.id = p_subject)
             else (select v.country_id from public.vehicles v where v.id = p_subject)
           end) r
   where r.is_required
     and not exists (
       select 1 from public.driver_documents dd
        where p_kind = 'driver' and dd.driver_id = p_subject and dd.document_type_id = r.id and dd.is_current
          and dd.verification_status <> 'rejected' and (dd.expires_at is null or dd.expires_at >= current_date))
     and not exists (
       select 1 from public.vehicle_documents vd
        where p_kind = 'vehicle' and vd.vehicle_id = p_subject and vd.document_type_id = r.id and vd.is_current
          and vd.verification_status <> 'rejected' and (vd.expires_at is null or vd.expires_at >= current_date));
$$;

revoke all on function private.missing_required_documents(text, uuid) from public, anon, authenticated;

-- What a verification request still lacks, for the checks team's page.
create or replace function public.verification_missing_documents(p_request uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_req public.verification_requests;
begin
  if not (public.has_permission('verify_driver') or public.has_permission('verify_vehicle')
          or public.has_permission('view_verifications')) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select * into v_req from public.verification_requests where id = p_request;
  return case
    when v_req.driver_id is not null then private.missing_required_documents('driver', v_req.driver_id)
    when v_req.vehicle_id is not null then private.missing_required_documents('vehicle', v_req.vehicle_id)
    else '{}'::text[]
  end;
end;
$$;

revoke all on function public.verification_missing_documents(uuid) from public, anon;
grant execute on function public.verification_missing_documents(uuid) to authenticated;

-- A fleet driver's or vehicle's documents against the catalogue.
create or replace function public.fleet_document_checklist(p_fleet uuid, p_kind text, p_subject uuid)
returns table (
  document_type_id uuid, code text, name text, is_required boolean, has_expiry boolean,
  document_id uuid, document_number text, expires_at date, verification_status text, rejection_reason text,
  is_missing boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_country uuid;
begin
  perform private.fleet_require(p_fleet, 'view_fleet', true);
  if p_kind = 'driver' then
    if not exists (select 1 from public.fleet_members fm where fm.fleet_id = p_fleet and fm.driver_id = p_subject) then
      raise exception 'This driver is not in your fleet' using errcode = 'P0002';
    end if;
    select d.country_id into v_country from public.drivers d where d.id = p_subject;
    perform public.log_pii_select(p_subject, 'driver_documents', 'document_number');
  elsif p_kind = 'vehicle' then
    if not private.fleet_has_vehicle(p_fleet, p_subject) then
      raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
    end if;
    select v.country_id into v_country from public.vehicles v where v.id = p_subject;
  else
    raise exception 'Unknown document owner' using errcode = '22023';
  end if;

  return query
    select r.id, r.code, r.name, r.is_required, r.has_expiry,
           doc.id, doc.document_number, doc.expires_at, doc.verification_status, doc.rejection_reason,
           (doc.id is null or doc.verification_status = 'rejected'
            or (doc.expires_at is not null and doc.expires_at < current_date))
      from public.document_requirements(p_kind, v_country) r
      left join lateral (
        select x.id, x.document_number, x.expires_at, x.verification_status, x.rejection_reason from (
          select dd.id, dd.document_number, dd.expires_at, dd.verification_status::text, dd.rejection_reason, dd.created_at
            from public.driver_documents dd
           where p_kind = 'driver' and dd.driver_id = p_subject and dd.document_type_id = r.id and dd.is_current
          union all
          select vd.id, vd.document_number, vd.expires_at, vd.verification_status::text, vd.rejection_reason, vd.created_at
            from public.vehicle_documents vd
           where p_kind = 'vehicle' and vd.vehicle_id = p_subject and vd.document_type_id = r.id and vd.is_current
        ) x order by x.created_at desc limit 1
      ) doc on true
     order by r.is_required desc, r.name;
end;
$$;

revoke all on function public.fleet_document_checklist(uuid, text, uuid) from public, anon;
grant execute on function public.fleet_document_checklist(uuid, text, uuid) to authenticated;

-- fleet_add_document: number required, expiry required for types that
-- expire, and the issuer recorded (same as the driver app asks).
drop function if exists public.fleet_add_document(uuid, text, uuid, uuid, text, text, bigint, text, date, date);

create or replace function public.fleet_add_document(
  p_fleet uuid,
  p_kind text,
  p_subject uuid,
  p_document_type uuid,
  p_file_path text,
  p_file_mime_type text,
  p_file_size_bytes bigint,
  p_document_number text default null,
  p_issued_at date default null,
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
  v_id uuid;
  v_previous uuid;
  v_request_type text;
  v_type public.document_types;
begin
  perform private.fleet_require(p_fleet, case when p_kind = 'driver' then 'manage_fleet_drivers' else 'manage_fleet_vehicles' end);
  if p_kind not in ('driver', 'vehicle') then
    raise exception 'Unknown document owner' using errcode = '22023';
  end if;
  if p_kind = 'driver' and not private.fleet_has_driver(p_fleet, p_subject) then
    raise exception 'This driver is not in your fleet' using errcode = 'P0002';
  end if;
  if p_kind = 'vehicle' and not private.fleet_has_vehicle(p_fleet, p_subject) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if coalesce(p_file_path, '') not like p_subject::text || '/%' or p_file_path like '%..%' then
    raise exception 'The file is not in this %''s folder', p_kind using errcode = '22023';
  end if;
  select * into v_type from public.document_types t
   where t.id = p_document_type and t.is_active and t.applies_to in (p_kind, 'both');
  if v_type.id is null then
    raise exception 'Choose a document type for a %', p_kind using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_document_number, ''))) = 0 then
    raise exception 'Enter the % number', v_type.name using errcode = '22023';
  end if;
  if v_type.has_expiry and p_expires_at is null then
    raise exception 'Enter the expiry date of the %', v_type.name using errcode = '22023';
  end if;
  if p_expires_at is not null and p_expires_at < current_date then
    raise exception 'This % has already expired', v_type.name using errcode = '22023';
  end if;
  if p_issued_at is not null and p_issued_at > current_date then
    raise exception 'The issue date cannot be in the future' using errcode = '22023';
  end if;

  if p_kind = 'driver' then
    select id into v_previous from public.driver_documents
     where driver_id = p_subject and document_type_id = p_document_type and is_current
     order by created_at desc limit 1;
    insert into public.driver_documents (
      driver_id, document_type_id, document_number, issued_at, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status, issuer
    ) values (
      p_subject, p_document_type, btrim(p_document_number), p_issued_at, p_expires_at,
      p_file_path, p_file_mime_type, p_file_size_bytes, 'pending', nullif(btrim(coalesce(p_issuer, '')), '')
    ) returning id into v_id;
    update public.driver_documents set is_current = false, superseded_by = v_id
     where driver_id = p_subject and document_type_id = p_document_type and is_current and id <> v_id;
    -- The licence on the driver record follows the driving-licence document.
    if v_type.code = 'driving_licence' then
      update public.drivers
         set licence_number = btrim(p_document_number),
             licence_expiry = coalesce(p_expires_at, licence_expiry),
             licence_country_id = coalesce(licence_country_id, country_id)
       where id = p_subject;
    end if;
    v_request_type := 'driver_verification';
  else
    select id into v_previous from public.vehicle_documents
     where vehicle_id = p_subject and document_type_id = p_document_type and is_current
     order by created_at desc limit 1;
    insert into public.vehicle_documents (
      vehicle_id, document_type_id, document_number, issued_at, expires_at, file_path, file_mime_type,
      file_size_bytes, verification_status, issuer
    ) values (
      p_subject, p_document_type, btrim(p_document_number), p_issued_at, p_expires_at,
      p_file_path, p_file_mime_type, p_file_size_bytes, 'pending', nullif(btrim(coalesce(p_issuer, '')), '')
    ) returning id into v_id;
    update public.vehicle_documents set is_current = false, superseded_by = v_id
     where vehicle_id = p_subject and document_type_id = p_document_type and is_current and id <> v_id;
    v_request_type := 'vehicle_verification';
  end if;

  if not exists (
    select 1 from public.verification_requests vr
     where vr.status in ('pending', 'in_review')
       and ((p_kind = 'driver' and vr.driver_id = p_subject) or (p_kind = 'vehicle' and vr.vehicle_id = p_subject))
  ) then
    insert into public.verification_requests (request_type, driver_id, vehicle_id, requested_by, status, priority)
    values (
      case when v_previous is not null and (
        (p_kind = 'driver' and exists (select 1 from public.drivers d where d.id = p_subject and d.verification_status = 'verified'))
        or (p_kind = 'vehicle' and exists (select 1 from public.vehicles v where v.id = p_subject and v.verification_status = 'verified'))
      ) then 'document_renewal' else v_request_type end,
      case when p_kind = 'driver' then p_subject end,
      case when p_kind = 'vehicle' then p_subject end,
      auth.uid(), 'pending', 'normal');
  end if;

  perform private.audit_admin_change('insert', p_kind || '_documents', v_id, null,
    jsonb_build_object('operation', 'fleet_add_document', 'fleet_id', p_fleet, 'subject', p_subject,
                       'document_type_id', p_document_type));
  return v_id;
end;
$$;

revoke all on function public.fleet_add_document(uuid, text, uuid, uuid, text, text, bigint, text, date, date, text) from public, anon;
grant execute on function public.fleet_add_document(uuid, text, uuid, uuid, text, text, bigint, text, date, date, text) to authenticated;

-- Approval checks the required documents (body otherwise as migration 0126).
create or replace function public.admin_approve_verification(
  p_request_id uuid,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_req public.verification_requests%rowtype;
  v_permission text;
  v_missing text[];
begin
  if v_actor is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select * into v_req
    from public.verification_requests
   where id = p_request_id
   for update;

  if not found then
    raise exception 'verification request % not found', p_request_id using errcode = 'P0002';
  end if;

  v_permission := case v_req.request_type
    when 'driver_verification' then 'verify_driver'
    when 'vehicle_verification' then 'verify_vehicle'
    when 'business_verification' then 'manage_business_verifications'
    else 'manage_verifications'
  end;

  if not public.has_permission(v_permission) then
    raise exception 'permission denied' using errcode = '42501';
  end if;

  -- Standard operations: a driver or vehicle is approved only with every
  -- document the catalogue requires (migration 0192), however it signed up.
  v_missing := case
    when v_req.driver_id is not null then private.missing_required_documents('driver', v_req.driver_id)
    when v_req.vehicle_id is not null then private.missing_required_documents('vehicle', v_req.vehicle_id)
    else '{}'::text[]
  end;
  if cardinality(v_missing) > 0 then
    raise exception 'Cannot approve yet. Missing or expired required documents: %', array_to_string(v_missing, ', ')
      using errcode = '23514';
  end if;

  update public.verification_requests
     set status = 'approved',
         reviewed_at = now(),
         decided_at = now(),
         decision_notes = p_notes,
         assigned_to = coalesce(assigned_to, v_actor),
         assigned_at = coalesce(assigned_at, now())
   where id = p_request_id;

  if v_req.driver_id is not null then
    update public.drivers
       set verification_status = 'verified',
           verified_at = now(),
           verified_by = v_actor,
           re_verification_due_at = now() + interval '12 months'
     where id = v_req.driver_id;
  end if;

  if v_req.vehicle_id is not null then
    update public.vehicles
       set verification_status = 'verified',
           verified_at = now(),
           verified_by = v_actor
     where id = v_req.vehicle_id;
  end if;

  if v_req.business_account_id is not null then
    update public.business_accounts
       set verified_at = now()
     where id = v_req.business_account_id;
  end if;

  insert into public.verification_history (
    verification_request_id, driver_id, vehicle_id, business_account_id,
    action, actor_id, notes
  ) values (
    v_req.id, v_req.driver_id, v_req.vehicle_id, v_req.business_account_id,
    'approved', v_actor, p_notes
  );

  insert into public.admin_actions_log (
    admin_profile_id, admin_role, permission_used, action, entity_type, entity_id, new_value
  ) values (
    v_actor,
    coalesce(public.admin_console_role(), 'admin'),
    v_permission,
    'verification.approved',
    'verification_request',
    p_request_id,
    jsonb_build_object('notes', p_notes)
  );
end;
$$;
