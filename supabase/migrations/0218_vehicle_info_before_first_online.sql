-- ============================================================================
-- SafeShift — Migration 0218
-- A driver can see their vehicle before they first go online.
--
-- driver_vehicle_info only read drivers.current_vehicle_id, which is set when
-- the driver first goes online. Until then it returned nothing, although the
-- vehicle was registered or even approved. It now falls back to a vehicle the
-- driver owns, drives or is assigned to: approved ones first, then the newest.
-- The current vehicle, when there is one, still wins.
-- ============================================================================

create or replace function public.driver_vehicle_info()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_build_object(
    'id', v.id,
    'registration_number', v.registration_number,
    'vehicle_type', vt.name,
    'vehicle_type_id', vt.id,
    'vehicle_type_code', vt.code,
    'vehicle_type_icon_url', vt.icon_url,
    'make', vm.name,
    'model', vmo.name,
    'year', v.year,
    'color', v.color,
    'capacity_kg', v.capacity_kg,
    'capacity_m3', v.capacity_m3,
    'verification_status', v.verification_status,
    'is_active', v.is_active,
    'photo_urls', v.photo_urls
  )
  from public.drivers d
  join public.vehicles v on v.id = coalesce(
    d.current_vehicle_id,
    (select own.id
       from public.vehicles own
      where own.is_active
        and (own.primary_driver_id = d.id
             or own.owner_profile_id = d.id
             or exists (select 1 from public.vehicle_assignments va
                         where va.vehicle_id = own.id
                           and va.driver_id = d.id
                           and va.is_active
                           and va.unassigned_at is null))
      order by (own.verification_status = 'verified') desc, own.created_at desc, own.id
      limit 1))
  join public.vehicle_types vt on vt.id = v.vehicle_type_id
  left join public.vehicle_makes vm on vm.id = v.make_id
  left join public.vehicle_models vmo on vmo.id = v.model_id
  where d.id = auth.uid();
$$;
