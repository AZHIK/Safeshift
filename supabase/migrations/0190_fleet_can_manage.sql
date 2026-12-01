-- ============================================================================
-- SafeShift — Migration 0190
-- A yes/no check the fleet-driver-create Edge Function asks as the caller:
-- may this person manage the drivers (or vehicles) of this fleet? Same rule
-- as the owner operations of migration 0189 (owner with the permission, or
-- staff whose manage_fleets covers the fleet).
-- ============================================================================

create or replace function public.fleet_can_manage(p_fleet uuid, p_what text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and case p_what
    when 'drivers' then private.fleet_can(p_fleet, 'manage_fleet_drivers')
    when 'vehicles' then private.fleet_can(p_fleet, 'manage_fleet_vehicles')
    else false
  end;
$$;

revoke all on function public.fleet_can_manage(uuid, text) from public, anon;
grant execute on function public.fleet_can_manage(uuid, text) to authenticated;
