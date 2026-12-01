import { redirect } from 'next/navigation';

import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

/**
 * Fleet operations pages (/fleet/...). A fleet owner works on their own
 * fleet; staff open a fleet from the Fleets list with ?fleet=<id>. The
 * database functions decide access either way (migration 0189).
 */

export type OwnedFleet = {
  id: string;
  name: string;
  registration_number: string | null;
  is_active: boolean;
  verified_at: string | null;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type FleetContext = {
  fleetId: string;
  /** The fleets the person owns (empty for staff). */
  owned: OwnedFleet[];
  /** "?fleet=<id>" when the fleet came from the address, to keep on links. */
  query: string;
  supabase: Awaited<ReturnType<typeof createClient>>;
};

export async function fleetContext(
  searchParams: Record<string, string | string[] | undefined>,
): Promise<FleetContext> {
  await requireArea('fleets');
  const supabase = await createClient();
  const asked =
    typeof searchParams.fleet === 'string' && UUID.test(searchParams.fleet)
      ? searchParams.fleet
      : null;
  const { data } = await supabase.rpc('fleet_my_fleets');
  const owned = (data ?? []) as OwnedFleet[];
  const fleetId = asked ?? owned[0]?.id;
  if (!fleetId) redirect('/fleets');
  return { fleetId, owned, query: asked ? `?fleet=${asked}` : '', supabase };
}

/** A fleet page link that keeps the chosen fleet. */
export function fleetHref(path: string, query: string, extra?: Record<string, string>): string {
  const params = new URLSearchParams(query.replace(/^\?/, ''));
  for (const [key, value] of Object.entries(extra ?? {})) params.set(key, value);
  const text = params.toString();
  return text ? `${path}?${text}` : path;
}

/** Whole local days in East Africa Time, as an ISO range [from, to). */
export function periodRange(
  from: string | undefined,
  to: string | undefined,
): { from: string; to: string; label: string } {
  const now = new Date(Date.now() + 3 * 3600_000);
  const monthStart = `${now.toISOString().slice(0, 7)}-01`;
  const today = now.toISOString().slice(0, 10);
  const valid = (d: string | undefined) =>
    d && /^\d{4}-\d{2}-\d{2}$/.test(d) && !Number.isNaN(Date.parse(d)) ? d : null;
  const start = valid(from) ?? monthStart;
  let end = valid(to) ?? today;
  if (end < start) end = start;
  const toExclusive = new Date(Date.parse(`${end}T00:00:00+03:00`) + 86_400_000).toISOString();
  return {
    from: new Date(`${start}T00:00:00+03:00`).toISOString(),
    to: toExclusive,
    label: `${start} to ${end}`,
  };
}
