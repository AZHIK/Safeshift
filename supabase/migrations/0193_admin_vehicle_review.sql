-- ============================================================================
-- SafeShift — Migration 0193
-- Admin console: one vehicle, for its verification decision.
--
-- The Document checks queue linked only driver requests to a page where they
-- can be decided (the driver page, migration 0138). A vehicle request had no
-- page: a fleet's vehicle has no owning driver, so it appeared nowhere a
-- decision could be made. This function returns everything the checks team
-- needs for a vehicle — details, owner (fleet or person), assigned driver,
-- documents, open requests, and the required documents still missing
-- (migration 0192) — as one permission-checked read.
--
-- Like admin_driver_detail it is SECURITY DEFINER and called with POST,
-- because vehicle_documents' row policy writes a PDPC access-log row that a
-- read-only GET cannot; it writes that row itself.
-- ============================================================================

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

comment on function public.admin_vehicle_review(uuid) is
  'One vehicle for its verification decision: details, owner, driver, documents (access-logged), open requests and missing required documents.';

revoke all on function public.admin_vehicle_review(uuid) from public, anon;
grant execute on function public.admin_vehicle_review(uuid) to authenticated;
