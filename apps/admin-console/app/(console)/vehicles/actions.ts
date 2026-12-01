'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';

import { friendlyError } from '@/lib/errors';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

/** Back to the vehicles list (with its filters) or a vehicle's check page. */
function backTo(formData: FormData): string {
  const value = String(formData.get('back') ?? '');
  return /^\/(vehicles|verifications\/vehicles\/[0-9a-f-]{36})(\?[\w=&%.+-]*)?$/i.test(value)
    ? value
    : '/vehicles';
}

function go(back: string, kind: 'done' | 'failed', message: string): never {
  const url = new URL(back, 'http://console.local');
  url.searchParams.delete('done');
  url.searchParams.delete('failed');
  url.searchParams.set(kind, kind === 'failed' ? friendlyError(message) : message);
  redirect(url.pathname + url.search);
}

/** Retire a vehicle from service, or bring it back (admin_set_vehicle_active). */
export async function setVehicleActiveAction(formData: FormData) {
  await requireArea('vehicles');
  const back = backTo(formData);
  const active = String(formData.get('active')) === 'true';
  const { error } = await (
    await createClient()
  ).rpc('admin_set_vehicle_active', {
    p_vehicle: String(formData.get('vehicle_id') ?? ''),
    p_active: active,
    p_reason: String(formData.get('reason') ?? '').trim() || (active ? 'Returned to service' : ''),
  });
  if (error) go(back, 'failed', error.message);
  revalidatePath('/vehicles');
  go(back, 'done', active ? 'Vehicle back in service.' : 'Vehicle retired.');
}
