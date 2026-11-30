import type { SupabaseClient } from '@supabase/supabase-js';

export type ProfileSummary = {
  profile_id: string;
  full_name: string | null;
  display_name: string | null;
  phone: string | null;
  email: string | null;
  primary_role: string | null;
  is_active: boolean | null;
};

export async function loadProfileSummaries(
  supabase: SupabaseClient,
  ids: Array<string | null | undefined>,
): Promise<Map<string, ProfileSummary>> {
  const unique = [...new Set(ids.filter((id): id is string => Boolean(id)))];
  if (unique.length === 0) return new Map();
  const { data, error } = await supabase.rpc('admin_profile_summaries', { p_ids: unique });
  if (error) return new Map();
  const map = new Map<string, ProfileSummary>();
  for (const row of (data ?? []) as ProfileSummary[]) {
    map.set(row.profile_id, row);
  }
  return map;
}

/**
 * Adds the person to rows that point at a profile, as `<key>` plus the
 * flattened `<key>_name` / `<key>_display_name` the configuration tables use.
 *
 * Profiles are never embedded in a table query: their row policy writes a
 * PDPC access-log row, which a read-only (GET) query cannot do, so the whole
 * query would fail. admin_profile_summaries reads and logs them instead.
 */
export async function attachProfiles(
  supabase: SupabaseClient,
  rows: Record<string, unknown>[],
  column = 'profile_id',
  key = 'profiles',
): Promise<void> {
  const ids = rows
    .map((row) => row[column])
    .filter((id): id is string => typeof id === 'string' && id.length > 0);
  if (ids.length === 0) return;
  const people = await loadProfileSummaries(supabase, ids);
  for (const row of rows) {
    const person = people.get(String(row[column] ?? ''));
    if (!person) continue;
    row[key] = {
      id: person.profile_id,
      full_name: person.full_name,
      display_name: person.display_name,
      email: person.email,
      phone: person.phone,
    };
    row[`${key}_name`] = person.full_name ?? person.display_name ?? person.email ?? person.phone;
    row[`${key}_display_name`] = person.display_name;
  }
}
