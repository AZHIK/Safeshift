import { describe, expect, it } from 'vitest';

import { alertStatusLabel, isSos, sortAlerts, type AlertRow } from '@/lib/alerts';
import { buildPayload, rowToValues } from '@/lib/configuration/validation';
import { policyResources } from '@/lib/configuration/resources/policies';
import { formatDeadline, fromStaffInput, toStaffInput } from '@/lib/format';
import { safeReturnPath, withMessage } from '@/lib/return-path';

const alert = (id: string, type: string, status: string, minutesAgo: number): AlertRow => ({
  id,
  alert_type: type,
  status,
  created_at: new Date(Date.UTC(2026, 10, 25, 12, 0) - minutesAgo * 60000).toISOString(),
});

describe('safety alert order', () => {
  it('keeps an older SOS in the first five when five newer routine alerts arrive', () => {
    const sos = alert('sos-old', 'sos', 'open', 90);
    const routine = [1, 2, 3, 4, 5].map((n) => alert(`check-${n}`, 'safety_check', 'open', n));
    const shown = sortAlerts([...routine, sos]).slice(0, 5);
    expect(shown[0].id).toBe('sos-old');
  });

  it('puts new alerts before seen ones, oldest new emergency first', () => {
    const order = sortAlerts([
      alert('seen-sos', 'sos', 'acknowledged', 1),
      alert('new-check', 'safety_check', 'open', 2),
      alert('new-sos-recent', 'emergency', 'open', 3),
      alert('new-sos-old', 'sos', 'open', 30),
    ]).map((a) => a.id);
    expect(order).toEqual(['new-sos-old', 'new-sos-recent', 'new-check', 'seen-sos']);
  });

  it('does not count routine safety checks as SOS, and names statuses plainly', () => {
    expect(isSos({ alert_type: 'safety_check' })).toBe(false);
    expect(isSos({ alert_type: 'emergency' })).toBe(true);
    expect(alertStatusLabel('open')).toBe('New alert');
    expect(alertStatusLabel('acknowledged')).toBe('Seen, still active');
  });
});

describe('East Africa Time', () => {
  it('shows a deadline in East Africa Time and names the zone', () => {
    expect(formatDeadline('2026-11-25T11:00:00Z')).toBe('25 Nov at 14:00 (East Africa Time)');
  });

  it('round-trips the reply-by input in East Africa Time', () => {
    expect(toStaffInput('2026-11-25T11:00:00Z')).toBe('2026-11-25T14:00');
    expect(fromStaffInput('2026-11-25T14:00')).toBe('2026-11-25T11:00:00.000Z');
    expect(fromStaffInput('not a date')).toBeNull();
  });
});

describe('tax rate as a percentage', () => {
  const taxRates = policyResources['tax-rates'];

  it('shows a stored 0.18 as 18 and saves 18 as 0.18', () => {
    expect(rowToValues(taxRates, { rate: 0.18 }).rate).toBe(18);
    expect(buildPayload(taxRates, { ...rowToValues(taxRates, {}), rate: '18' }).rate).toBe(0.18);
    expect(buildPayload(taxRates, { ...rowToValues(taxRates, {}), rate: '7.5' }).rate).toBe(0.075);
  });
});

describe('return paths', () => {
  const form = (value: string) => {
    const fd = new FormData();
    fd.set('return_to', value);
    return fd;
  };

  it('returns to an allowed page with its filters, and nowhere else', () => {
    const allowed = ['/dashboard', '/incidents'];
    expect(safeReturnPath(form('/incidents?status=open&type=sos'), allowed, '/incidents')).toBe(
      '/incidents?status=open&type=sos',
    );
    expect(safeReturnPath(form('//evil.example'), allowed, '/incidents')).toBe('/incidents');
    expect(safeReturnPath(form('https://evil.example/dashboard'), allowed, '/incidents')).toBe(
      '/incidents',
    );
    expect(safeReturnPath(form('/payments'), allowed, '/incidents')).toBe('/incidents');
  });

  it('keeps filters, replaces an earlier message, and lands on the row', () => {
    expect(withMessage('/incidents?status=open&ok=old', 'ok', 'Seen by you.', 'alert-1')).toBe(
      '/incidents?status=open&ok=Seen%20by%20you.#alert-1',
    );
  });
});
