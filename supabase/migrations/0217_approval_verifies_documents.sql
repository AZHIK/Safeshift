-- ============================================================================
-- SafeShift — Migration 0217
-- Approving a driver or vehicle also approves the documents it was checked on.
--
-- admin_approve_verification marked the request and the driver or vehicle, but
-- left every document "pending", including renewals. Only current documents
-- still waiting are approved: rejected, replaced and expired ones stay as is.
-- ============================================================================

do $$
declare
  v_def text := pg_get_functiondef('public.admin_approve_verification(uuid, text)'::regprocedure);
  v_driver text := $q$  if v_req.driver_id is not null then
    update public.drivers$q$;
  v_vehicle text := $q$  if v_req.vehicle_id is not null then
    update public.vehicles$q$;
begin
  if position(v_driver in v_def) = 0 or position(v_vehicle in v_def) = 0 then
    raise exception 'admin_approve_verification: driver or vehicle update not found';
  end if;
  v_def := replace(v_def, v_driver, $q$  if v_req.driver_id is not null then
    update public.driver_documents
       set verification_status = 'verified', verified_at = now(), verified_by = v_actor
     where driver_id = v_req.driver_id
       and is_current
       and verification_status = 'pending'
       and (expires_at is null or expires_at >= current_date);
    update public.drivers$q$);
  v_def := replace(v_def, v_vehicle, $q$  if v_req.vehicle_id is not null then
    update public.vehicle_documents
       set verification_status = 'verified', verified_at = now(), verified_by = v_actor
     where vehicle_id = v_req.vehicle_id
       and is_current
       and verification_status = 'pending'
       and (expires_at is null or expires_at >= current_date);
    update public.vehicles$q$);
  execute v_def;
end;
$$;

-- Approvals made before this fix: documents unchanged since the decision.
update public.driver_documents dd
   set verification_status = 'verified', verified_at = d.verified_at, verified_by = d.verified_by
  from public.drivers d
 where d.id = dd.driver_id
   and d.verification_status = 'verified'
   and dd.is_current
   and dd.verification_status = 'pending'
   and greatest(dd.created_at, dd.updated_at) <= d.verified_at
   and (dd.expires_at is null or dd.expires_at >= current_date);

update public.vehicle_documents vd
   set verification_status = 'verified', verified_at = v.verified_at, verified_by = v.verified_by
  from public.vehicles v
 where v.id = vd.vehicle_id
   and v.verification_status = 'verified'
   and vd.is_current
   and vd.verification_status = 'pending'
   and greatest(vd.created_at, vd.updated_at) <= v.verified_at
   and (vd.expires_at is null or vd.expires_at >= current_date);
