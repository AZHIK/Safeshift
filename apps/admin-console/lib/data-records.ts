/**
 * Helpers for the generic record pages (/data) and the row action menus.
 *
 * The database decides what may be written (admin_record_* functions,
 * migration 0182); these helpers only shape keys and form values.
 */

import { redirect } from 'next/navigation';
import { cache } from 'react';

import { getAdminSession } from '@/lib/auth';

import { getCallerPermissions } from '@/lib/configuration/guard';
import { createClient } from '@/lib/supabase/server';

export type RecordKey = Record<string, string>;

export {
  fieldLabel,
  formValue,
  FormValueError,
  type InputKind,
  inputKind,
  isSystemColumn,
  parseRecordForm,
  type RecordColumn,
} from '@/lib/record-fields';

const TABLE_RE = /^[a-z_][a-z0-9_]{0,62}$/;

export function isTableName(value: string): boolean {
  return TABLE_RE.test(value);
}

/** URL-safe token for a primary key ({"id": "..."} or composite). */
export function encodeKey(key: RecordKey): string {
  return Buffer.from(JSON.stringify(key), 'utf8').toString('base64url');
}

export function decodeKey(token: string): RecordKey | null {
  try {
    const value = JSON.parse(Buffer.from(token, 'base64url').toString('utf8')) as unknown;
    if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
    const entries = Object.entries(value as Record<string, unknown>);
    if (
      entries.length === 0 ||
      entries.some(([, v]) => typeof v !== 'string' && typeof v !== 'number')
    )
      return null;
    return Object.fromEntries(entries.map(([k, v]) => [k, String(v)]));
  } catch {
    return null;
  }
}

/** The key of a row, from its primary-key columns. */
export function keyOf(row: Record<string, unknown>, primaryKey: string[]): RecordKey {
  return Object.fromEntries(primaryKey.map((c) => [c, String(row[c] ?? '')]));
}

export function recordHref(table: string, key: RecordKey | string, suffix = ''): string {
  const k = typeof key === 'string' ? { id: key } : key;
  return `/data/${table}/${encodeKey(k)}${suffix}`;
}

/**
 * Tables staff may edit with their own area's permission (mirrors
 * private.record_domain_permission, migration 0183). Everything else needs
 * manage_records.
 */
export const TABLE_PERMISSION: Readonly<Record<string, string>> = {
  regulated_tariffs: 'manage_regulated_tariffs',
  vehicle_types: 'manage_vehicle_catalog',
  cargo_types: 'manage_cargo_catalog',
  cargo_categories: 'manage_cargo_catalog',
  promo_codes: 'manage_promotions',
  promo_code_eligibility_rules: 'manage_promotions',
  fleets: 'manage_fleets',
  fleet_members: 'manage_fleets',
  fleet_vehicles: 'manage_fleets',
  support_categories: 'manage_tickets',
  announcements: 'send_notification',
};

export type RecordAccess = {
  /** The caller holds manage_records (every table). */
  canManage: boolean;
  /** Tables the caller may open and edit through the record pages. */
  allowed: (table: string) => boolean;
  /** Tables whose rows cannot be edited raw, with the reason. */
  blocked: Map<string, string>;
};

/** Per-request: which tables the caller may manage, and which are append-only. */
export const getRecordAccess = cache(async (): Promise<RecordAccess> => {
  const { permissions } = await getCallerPermissions();
  const domain = (table: string) =>
    Boolean(TABLE_PERMISSION[table] && permissions.has(TABLE_PERMISSION[table]));
  if (!permissions.has('manage_records'))
    return { canManage: false, allowed: domain, blocked: new Map() };
  const { data, error } = await (await createClient()).rpc('admin_record_tables');
  const blocked = new Map<string, string>();
  if (!error) {
    for (const row of (data ?? []) as { table_name: string; write_block: string | null }[]) {
      if (row.write_block) blocked.set(row.table_name, row.write_block);
    }
  }
  const canManage = !error;
  return { canManage, allowed: (table) => canManage || domain(table), blocked };
});

/** Guard for /data/<table> pages and actions: manage_records or the table's own permission. */
export async function requireRecordTable(table: string): Promise<void> {
  if (!(await getAdminSession())) redirect('/login?error=Sign in with an admin account.');
  if (!(await getRecordAccess()).allowed(table)) redirect('/dashboard');
}

/**
 * Tables whose rows come from their own flow (an account is made by signing
 * up or by inviting staff; a country or city from reference data), so a form
 * never offers to add one in place.
 */
const OWN_FLOW_TABLES = new Set([
  'profiles',
  // From reference data, checked on their own Settings pages (ISO standards,
  // official boundaries): never added in place from another form.
  'countries',
  'currencies',
  'languages',
  'regions',
  'cities',
]);

/**
 * Whether the caller may add a row to a table from a dropdown's + button:
 * they can edit the table and it is not append-only.
 */
export async function canQuickCreate(table: string | null | undefined): Promise<boolean> {
  if (!table || !isTableName(table) || OWN_FLOW_TABLES.has(table)) return false;
  if (!(await getAdminSession())) return false;
  const access = await getRecordAccess();
  return access.allowed(table) && !access.blocked.has(table);
}

/** canQuickCreate for several tables: the ones that may be added to. */
export async function quickCreateTables(tables: string[]): Promise<string[]> {
  const unique = [...new Set(tables)];
  const allowed = await Promise.all(unique.map((t) => canQuickCreate(t)));
  return unique.filter((_, i) => allowed[i]);
}
