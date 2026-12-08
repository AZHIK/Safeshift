import { describe, expect, it } from 'vitest';

import { isSystemColumn, parseRecordForm, type RecordColumn } from '@/lib/record-fields';

const col = (column_name: string, over: Partial<RecordColumn> = {}): RecordColumn => ({
  column_name,
  data_type: 'text',
  is_nullable: true,
  has_default: false,
  is_primary_key: false,
  is_generated: false,
  references_table: null,
  enum_values: null,
  ...over,
});

describe('system-filled columns', () => {
  it('leaves out event times, who-did-it, generated keys and what the database reports', () => {
    for (const name of [
      'created_at',
      'updated_at',
      'verified_at',
      'completed_at',
      'created_by',
      'verified_by',
    ]) {
      expect(isSystemColumn(col(name))).toBe(true);
    }
    expect(isSystemColumn(col('id', { is_primary_key: true, has_default: true }))).toBe(true);
    expect(isSystemColumn(col('share_token', { is_system: true }))).toBe(true);
    expect(isSystemColumn(col('total', { is_generated: true }))).toBe(true);
  });

  it('keeps planned times, typed keys and ordinary fields', () => {
    for (const name of [
      'starts_at',
      'expires_at',
      'launched_at',
      'scheduled_at',
      'name',
      'status',
    ]) {
      expect(isSystemColumn(col(name))).toBe(false);
    }
    expect(isSystemColumn(col('code', { is_primary_key: true }))).toBe(false);
  });

  it('never sends system columns, even if a form posts them', () => {
    const data = new FormData();
    data.set('f:name', 'Arusha');
    data.set('f:created_at', '2000-01-01');
    data.set('f:verified_by', 'someone');
    expect(
      parseRecordForm([col('name'), col('created_at'), col('verified_by')], data, 'create'),
    ).toEqual({ name: 'Arusha' });
  });
});
