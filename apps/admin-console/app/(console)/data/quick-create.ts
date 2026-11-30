'use server';

import { revalidatePath } from 'next/cache';

import {
  canQuickCreate,
  FormValueError,
  isTableName,
  parseRecordForm,
  type RecordColumn,
} from '@/lib/data-records';
import {
  loadRecordNames,
  loadReferenceChoices,
  type ReferenceChoices,
  type ReferenceOption,
} from '@/lib/record-labels';
import { friendlyError } from '@/lib/errors';
import { createClient } from '@/lib/supabase/server';

/**
 * The "+" next to a dropdown: add a row to the table the dropdown picks
 * from, without leaving the form. The database still decides what may be
 * written (admin_record_insert); these actions only refuse early.
 */

export type QuickCreateForm =
  | { ok: true; columns: RecordColumn[]; references: Record<string, ReferenceChoices> }
  | { ok: false; error: string };

export type QuickCreateResult =
  { ok: true; option: ReferenceOption } | { ok: false; error: string };

const NOT_ALLOWED = 'You cannot add records to this list.';

async function columnsOf(table: string): Promise<RecordColumn[] | string> {
  const { data, error } = await (
    await createClient()
  ).rpc('admin_record_columns', { p_table: table });
  if (error) return error.message;
  return (data ?? []) as RecordColumn[];
}

/** Which of these tables the caller may add rows to from a dropdown. */
export async function quickCreatableTables(tables: string[]): Promise<string[]> {
  if (!Array.isArray(tables)) return [];
  const names = [...new Set(tables.filter((t) => typeof t === 'string' && isTableName(t)))].slice(
    0,
    25,
  );
  const allowed = await Promise.all(names.map((t) => canQuickCreate(t)));
  return names.filter((_, i) => allowed[i]);
}

/** The fields of the add form for a table, with dropdown choices of its own. */
export async function loadQuickCreateForm(table: string): Promise<QuickCreateForm> {
  if (!(await canQuickCreate(table))) return { ok: false, error: NOT_ALLOWED };
  const columns = await columnsOf(table);
  if (typeof columns === 'string') return { ok: false, error: columns };
  if (columns.filter((c) => c.is_primary_key).length !== 1)
    return { ok: false, error: NOT_ALLOWED };
  return { ok: true, columns, references: await loadReferenceChoices(table, columns) };
}

/** Adds the row and returns it as a dropdown choice (its key and name). */
export async function quickCreateRecord(
  table: string,
  formData: FormData,
): Promise<QuickCreateResult> {
  if (!(await canQuickCreate(table))) return { ok: false, error: NOT_ALLOWED };
  const columns = await columnsOf(table);
  if (typeof columns === 'string') return { ok: false, error: columns };
  const pk = columns.filter((c) => c.is_primary_key);
  if (pk.length !== 1) return { ok: false, error: NOT_ALLOWED };
  let values: Record<string, unknown>;
  try {
    values = parseRecordForm(columns, formData, 'create');
  } catch (error) {
    if (error instanceof FormValueError) return { ok: false, error: error.message };
    throw error;
  }
  const { data, error } = await (
    await createClient()
  ).rpc('admin_record_insert', { p_table: table, p_values: values });
  if (error) return { ok: false, error: friendlyError(error.message) };
  const value = String(((data ?? {}) as Record<string, unknown>)[pk[0].column_name] ?? '');
  if (!value) return { ok: false, error: 'The record was saved but its key was not returned.' };
  const names = await loadRecordNames(table, [value]);
  revalidatePath('/', 'layout');
  return { ok: true, option: { value, label: names[value] ?? value } };
}
