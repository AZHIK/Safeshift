/**
 * Form helpers for database records that are safe in the browser: column
 * types, field kinds and the parsing of submitted record forms.
 */

export type RecordColumn = {
  column_name: string;
  data_type: string;
  is_nullable: boolean;
  has_default: boolean;
  is_primary_key: boolean;
  is_generated: boolean;
  references_table: string | null;
  enum_values: string[] | null;
  /**
   * Filled by the database or by the workflow that owns it (event times,
   * who did it, counters, tokens): never typed into a form. Reported by
   * admin_record_columns (migration 0186); isSystemColumn also works it out
   * from the name for a database that does not report it yet.
   */
  is_system?: boolean;
};

/** Times an operator plans or records by hand (mirrors private.record_settable_time). */
const SETTABLE_TIMES = new Set([
  'starts_at',
  'ends_at',
  'expires_at',
  'scheduled_at',
  'due_at',
  'occurred_at',
  'launched_at',
]);

/**
 * Whether a column is filled automatically and so is left out of forms.
 * A key the person types (no default) is never system-filled.
 */
export function isSystemColumn(column: RecordColumn): boolean {
  if (column.is_generated) return true;
  if (column.is_primary_key) return column.has_default;
  if (column.is_system) return true;
  if (SETTABLE_TIMES.has(column.column_name)) return false;
  return /_(at|by)$/.test(column.column_name);
}

export type InputKind =
  'boolean' | 'enum' | 'json' | 'number' | 'date' | 'timestamp' | 'longtext' | 'text';

/** "country_id" → "Country", "owner_profile_id" → "Owner profile". */
export function fieldLabel(column: string): string {
  const base = column.replace(/_id$/, '').replace(/_/g, ' ');
  return base.charAt(0).toUpperCase() + base.slice(1);
}

export function inputKind(column: RecordColumn): InputKind {
  const t = column.data_type.toLowerCase();
  if (t === 'boolean') return 'boolean';
  if (column.enum_values?.length) return 'enum';
  if (t === 'json' || t === 'jsonb' || t.endsWith('[]')) return 'json';
  if (/^(smallint|integer|bigint|numeric|real|double precision|decimal)/.test(t)) return 'number';
  if (t === 'date') return 'date';
  if (t.startsWith('timestamp')) return 'timestamp';
  if (t === 'text' && !column.is_primary_key) return 'longtext';
  return 'text';
}

/** A value as the form shows it. */
export function formValue(value: unknown): string {
  if (value === null || value === undefined) return '';
  if (typeof value === 'object') return JSON.stringify(value, null, 2);
  return String(value);
}

export class FormValueError extends Error {}

/**
 * Turns submitted fields ("f:<column>") into the JSON object the database
 * functions take. On create, blank fields are left out so defaults apply;
 * on edit, a blank nullable field becomes null and a blank required field
 * is left unchanged. Keys are never sent on edit, and system-filled
 * columns (isSystemColumn) never at all.
 */
export function parseRecordForm(
  columns: RecordColumn[],
  formData: FormData,
  mode: 'create' | 'edit',
): Record<string, unknown> {
  const values: Record<string, unknown> = {};
  for (const column of columns) {
    if (isSystemColumn(column)) continue;
    if (mode === 'edit' && column.is_primary_key) continue;
    const name = `f:${column.column_name}`;
    if (!formData.has(name)) continue;
    const raw = String(formData.get(name) ?? '');
    const kind = inputKind(column);
    if (raw.trim() === '') {
      if (mode === 'edit' && column.is_nullable) values[column.column_name] = null;
      continue;
    }
    switch (kind) {
      case 'boolean':
        values[column.column_name] = raw === 'true';
        break;
      case 'number': {
        const n = Number(raw);
        if (!Number.isFinite(n)) throw new FormValueError(`${column.column_name} must be a number`);
        values[column.column_name] = n;
        break;
      }
      case 'json':
        try {
          values[column.column_name] = JSON.parse(raw);
        } catch {
          throw new FormValueError(`${column.column_name} must be valid JSON`);
        }
        break;
      default:
        values[column.column_name] = raw;
    }
  }
  return values;
}
