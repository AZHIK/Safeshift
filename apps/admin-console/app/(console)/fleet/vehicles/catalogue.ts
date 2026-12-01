import type { FleetContext } from '@/lib/fleet';

/** Catalogue lists for the add-vehicle form (an unreadable list is just left out). */
export async function vehicleCatalogue(supabase: FleetContext['supabase']) {
  const [types, makes, models] = await Promise.all([
    supabase.from('vehicle_types').select('id, name').eq('is_active', true).order('display_order'),
    supabase.from('vehicle_makes').select('id, name').order('name'),
    supabase.from('vehicle_models').select('id, name, make_id').order('name'),
  ]);
  return {
    types: (types.data ?? []) as { id: string; name: string }[],
    makes: (makes.data ?? []) as { id: string; name: string }[],
    models: (models.data ?? []) as { id: string; name: string; make_id: string }[],
  };
}
