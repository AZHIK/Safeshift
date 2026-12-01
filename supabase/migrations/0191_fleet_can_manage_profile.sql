-- ============================================================================
-- SafeShift — Migration 0191
-- fleet_can_manage (migration 0190) also answers for the fleet's details:
-- the console shows the edit form only to people who may save it.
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
    when 'profile' then private.fleet_can(p_fleet, 'manage_fleet_profile')
    when 'earnings' then private.fleet_can(p_fleet, 'view_fleet_earnings', true)
    else false
  end;
$$;
