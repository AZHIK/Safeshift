-- ============================================================================
-- SafeShift — Migration 0194
-- Photos: a driver's profile picture and a vehicle's photo are required.
--
-- Every driver gives a profile picture and every vehicle at least one photo,
-- whether the driver signs up in the driver app or a fleet owner adds them in
-- the console (the one standard of migration 0192). Approval checks them like
-- documents.
--
--   * profile-photos: a private bucket, one folder per person. The person,
--     the fleet owner of a fleet driver, and staff who view people can read;
--     the person and their fleet owner can upload. profiles.avatar_url holds
--     the path.
--   * Vehicle photos stay where the driver page already reads them: paths in
--     vehicles.photo_urls, files in the vehicle-documents bucket.
--   * fleet_set_driver_photo / fleet_add_vehicle_photos: the owner's writes.
--   * missing_required_documents also reports "Profile photo" and "Vehicle
--     photo", so approval refuses a driver or vehicle without one.
--   * admin_set_vehicle_active: staff retire or reinstate any vehicle.
--   * admin_vehicle_review also returns the vehicle's photos.
-- ============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-photos', 'profile-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists profile_photos_own_insert on storage.objects;
create policy profile_photos_own_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists profile_photos_own_update on storage.objects;
create policy profile_photos_own_update on storage.objects for update to authenticated
  using (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists profile_photos_select on storage.objects;
create policy profile_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'profile-photos' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.owns_fleet_driver_folder((storage.foldername(name))[1])
    or (select public.has_permission('view_all_drivers'))
    or (select public.has_permission('view_all_users'))
    or (select public.has_permission('verify_driver'))));
drop policy if exists profile_photos_fleet_owner_insert on storage.objects;
create policy profile_photos_fleet_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'profile-photos' and public.owns_fleet_driver_folder((storage.foldername(name))[1]));

-- The fleet owner sets their driver's profile picture (already uploaded).
create or replace function public.fleet_set_driver_photo(p_fleet uuid, p_driver uuid, p_path text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_drivers');
  if not private.fleet_has_driver(p_fleet, p_driver) then
    raise exception 'This driver is not in your fleet' using errcode = 'P0002';
  end if;
  if coalesce(p_path, '') not like p_driver::text || '/%' or p_path like '%..%' then
    raise exception 'The photo is not in this driver''s folder' using errcode = '22023';
  end if;
  update public.profiles set avatar_url = p_path where id = p_driver;
  perform private.audit_admin_change('update', 'profiles', p_driver, null,
    jsonb_build_object('operation', 'fleet_set_driver_photo', 'fleet_id', p_fleet));
end;
$$;

-- The fleet owner adds photos of a vehicle (already uploaded); at most six kept.
create or replace function public.fleet_add_vehicle_photos(p_fleet uuid, p_vehicle uuid, p_paths text[])
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_path text;
begin
  perform private.fleet_require(p_fleet, 'manage_fleet_vehicles');
  if not private.fleet_has_vehicle(p_fleet, p_vehicle) then
    raise exception 'This vehicle is not in your fleet' using errcode = 'P0002';
  end if;
  if coalesce(cardinality(p_paths), 0) = 0 then
    raise exception 'Add at least one photo of the vehicle' using errcode = '22023';
  end if;
  foreach v_path in array p_paths loop
    if coalesce(v_path, '') not like p_vehicle::text || '/%' or v_path like '%..%' then
      raise exception 'A photo is not in this vehicle''s folder' using errcode = '22023';
    end if;
  end loop;
  update public.vehicles
     set photo_urls = (select array_agg(p) from (
           select p from unnest(coalesce(photo_urls, '{}'::text[]) || p_paths) with ordinality u(p, o)
            order by o desc limit 6) x)
   where id = p_vehicle;
  perform private.audit_admin_change('update', 'vehicles', p_vehicle, null,
    jsonb_build_object('operation', 'fleet_add_vehicle_photos', 'fleet_id', p_fleet, 'count', cardinality(p_paths)));
end;
$$;

-- A fleet driver's profile picture path, or a fleet vehicle's photo paths.
create or replace function public.fleet_media(p_fleet uuid, p_kind text, p_subject uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.fleet_require(p_fleet, 'view_fleet', true);
  if p_kind = 'driver' and private.fleet_has_driver(p_fleet, p_subject) then
    return (select case when p.avatar_url is null then '{}'::text[] else array[p.avatar_url] end
              from public.profiles p where p.id = p_subject);
  elsif p_kind = 'vehicle' and private.fleet_has_vehicle(p_fleet, p_subject) then
    return (select coalesce(v.photo_urls, '{}'::text[]) from public.vehicles v where v.id = p_subject);
  end if;
  raise exception 'Not in your fleet' using errcode = 'P0002';
end;
$$;

revoke all on function public.fleet_set_driver_photo(uuid, uuid, text) from public, anon;
revoke all on function public.fleet_add_vehicle_photos(uuid, uuid, text[]) from public, anon;
revoke all on function public.fleet_media(uuid, text, uuid) from public, anon;
grant execute on function public.fleet_set_driver_photo(uuid, uuid, text) to authenticated;
grant execute on function public.fleet_add_vehicle_photos(uuid, uuid, text[]) to authenticated;
grant execute on function public.fleet_media(uuid, text, uuid) to authenticated;

-- Required documents, plus the profile picture or the vehicle photo.
create or replace function private.missing_required_documents(p_kind text, p_subject uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(x.name order by x.name), '{}')
    from (
      select r.name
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
              and vd.verification_status <> 'rejected' and (vd.expires_at is null or vd.expires_at >= current_date))
      union all
      select 'Profile photo'
       where p_kind = 'driver'
         and not exists (select 1 from public.profiles p where p.id = p_subject and nullif(btrim(p.avatar_url), '') is not null)
      union all
      select 'Vehicle photo'
       where p_kind = 'vehicle'
         and not exists (select 1 from public.vehicles v where v.id = p_subject and cardinality(coalesce(v.photo_urls, '{}')) > 0)
    ) x;
$$;

revoke all on function private.missing_required_documents(text, uuid) from public, anon, authenticated;

-- Staff retire or reinstate any vehicle.
create or replace function public.admin_set_vehicle_active(p_vehicle uuid, p_active boolean, p_reason text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_vehicle public.vehicles;
begin
  if not (public.has_permission('verify_vehicle') or public.has_permission('manage_fleets')) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select * into v_vehicle from public.vehicles where id = p_vehicle for update;
  if v_vehicle.id is null then
    raise exception 'Vehicle not found' using errcode = 'P0002';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Give a reason of at least 3 characters' using errcode = '22023';
  end if;
  if not p_active then
    if exists (select 1 from public.jobs j where j.vehicle_id = p_vehicle
                and j.status not in ('completed', 'cancelled', 'requested', 'quoted')) then
      raise exception 'This vehicle is on a job. Retire it once the job is finished' using errcode = '23514';
    end if;
    update public.vehicle_assignments
       set is_active = false, unassigned_at = now(), unassign_reason = 'Vehicle retired by SafeShift: ' || btrim(p_reason)
     where vehicle_id = p_vehicle and is_active;
    update public.drivers set current_vehicle_id = null where current_vehicle_id = p_vehicle;
  end if;
  update public.vehicles set is_active = p_active where id = p_vehicle;
  perform private.audit_admin_change('admin_override', 'vehicles', p_vehicle,
    jsonb_build_object('is_active', v_vehicle.is_active),
    jsonb_build_object('is_active', p_active, 'reason', btrim(p_reason)));
end;
$$;

revoke all on function public.admin_set_vehicle_active(uuid, boolean, text) from public, anon;
grant execute on function public.admin_set_vehicle_active(uuid, boolean, text) to authenticated;

-- The review page also shows the vehicle's photos (body otherwise as 0193).
create or replace function public.admin_vehicle_review(p_vehicle_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_vehicle public.vehicles%rowtype;
  v_can_review boolean;
  v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not (public.has_permission('verify_vehicle') or public.has_permission('view_all_vehicles')
          or public.has_permission('view_verifications')) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select * into v_vehicle from public.vehicles where id = p_vehicle_id;
  if not found then
    raise exception 'vehicle % not found', p_vehicle_id using errcode = 'P0002';
  end if;
  v_can_review := public.has_permission('verify_vehicle');

  v_person := coalesce(v_vehicle.owner_profile_id, v_vehicle.primary_driver_id);
  if v_can_review then
    perform public.log_pii_select(v_person, 'vehicle_documents', 'document_number,file_path');
  end if;

  return jsonb_build_object(
    'vehicle', jsonb_build_object(
      'id', v_vehicle.id,
      'registration_number', v_vehicle.registration_number,
      'vehicle_type_name', (select vt.name from public.vehicle_types vt where vt.id = v_vehicle.vehicle_type_id),
      'make', (select m.name from public.vehicle_makes m where m.id = v_vehicle.make_id),
      'model', (select m.name from public.vehicle_models m where m.id = v_vehicle.model_id),
      'year', v_vehicle.year,
      'color', v_vehicle.color,
      'capacity_kg', v_vehicle.capacity_kg,
      'capacity_m3', v_vehicle.capacity_m3,
      'photo_urls', to_jsonb(coalesce(v_vehicle.photo_urls, '{}'::text[])),
      'country_name', (select c.name from public.countries c where c.id = v_vehicle.country_id),
      'home_city_name', (select c.name from public.cities c where c.id = v_vehicle.home_city_id),
      'owner_type', v_vehicle.owner_type,
      'verification_status', v_vehicle.verification_status,
      'rejection_reason', v_vehicle.rejection_reason,
      'verified_at', v_vehicle.verified_at,
      'is_active', v_vehicle.is_active,
      'created_at', v_vehicle.created_at
    ),
    'owner', jsonb_build_object(
      'type', v_vehicle.owner_type,
      'fleet_id', v_vehicle.owner_fleet_id,
      'fleet_name', (select f.name from public.fleets f where f.id = v_vehicle.owner_fleet_id),
      'profile_id', v_person,
      'person_name', (select coalesce(p.full_name, p.display_name) from public.profiles p where p.id = v_person),
      'business_name', (select coalesce(b.trading_name, b.legal_name) from public.business_accounts b
                         where b.id = v_vehicle.owner_business_account_id)
    ),
    'assigned_driver', (
      select jsonb_build_object('id', va.driver_id, 'name', coalesce(p.full_name, p.display_name))
        from public.vehicle_assignments va join public.profiles p on p.id = va.driver_id
       where va.vehicle_id = p_vehicle_id and va.is_active limit 1),
    'documents', case when v_can_review then (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', vd.id, 'document_code', dt.code, 'document_name', dt.name,
               'document_number', vd.document_number, 'issuer', vd.issuer,
               'issued_at', vd.issued_at, 'expires_at', vd.expires_at,
               'file_path', vd.file_path, 'file_mime_type', vd.file_mime_type,
               'verification_status', vd.verification_status, 'rejection_reason', vd.rejection_reason,
               'is_current', vd.is_current, 'created_at', vd.created_at)
             order by vd.is_current desc, vd.created_at desc), '[]'::jsonb)
        from public.vehicle_documents vd join public.document_types dt on dt.id = vd.document_type_id
       where vd.vehicle_id = p_vehicle_id) else '[]'::jsonb end,
    'missing_documents', to_jsonb(private.missing_required_documents('vehicle', p_vehicle_id)),
    'requests', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', vr.id, 'request_type', vr.request_type, 'status', vr.status,
               'priority', vr.priority, 'submitted_at', vr.submitted_at,
               'decision_notes', vr.decision_notes, 'decided_at', vr.decided_at)
             order by vr.submitted_at desc), '[]'::jsonb)
        from public.verification_requests vr where vr.vehicle_id = p_vehicle_id),
    'permissions', jsonb_build_object('can_review_vehicle', v_can_review)
  );
end;
$$;

