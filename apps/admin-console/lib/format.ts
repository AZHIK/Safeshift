export function formatMoney(value: unknown, currency = 'TZS'): string {
  const amount = Number(value ?? 0);
  if (!Number.isFinite(amount)) return `${currency} 0`;
  return `${currency} ${new Intl.NumberFormat('en-TZ', { maximumFractionDigits: 0 }).format(amount)}`;
}

/**
 * Staff work in Tanzania, so times are shown in East Africa Time whatever the
 * server's own clock zone is. EAT is UTC+3 all year (no daylight saving).
 */
export const STAFF_TIME_ZONE = 'Africa/Dar_es_Salaam';
export const STAFF_TIME_ZONE_NAME = 'East Africa Time';
const STAFF_UTC_OFFSET = '+03:00';

function toDate(value: unknown): Date | null {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(String(value));
  return Number.isNaN(date.getTime()) ? null : date;
}

export function formatDate(value: unknown): string {
  if (!value) return '—';
  const date = toDate(value);
  if (!date) return String(value);
  return new Intl.DateTimeFormat('en-GB', {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone: STAFF_TIME_ZONE,
  }).format(date);
}

/** "25 Nov at 14:00 (East Africa Time)": a deadline, with its time zone named. */
export function formatDeadline(value: unknown): string {
  const date = toDate(value);
  if (!date) return '—';
  const parts = new Intl.DateTimeFormat('en-GB', {
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
    timeZone: STAFF_TIME_ZONE,
  }).formatToParts(date);
  const part = (type: string) => parts.find((p) => p.type === type)?.value ?? '';
  return `${part('day')} ${part('month')} at ${part('hour')}:${part('minute')} (${STAFF_TIME_ZONE_NAME})`;
}

/** "5 min ago", "3 h ago", "2 days ago". */
export function formatAgo(value: unknown, now: Date = new Date()): string {
  const date = toDate(value);
  if (!date) return '—';
  const minutes = Math.max(0, Math.round((now.getTime() - date.getTime()) / 60000));
  if (minutes < 1) return 'just now';
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  if (hours < 48) return `${hours} h ago`;
  return `${Math.round(hours / 24)} days ago`;
}

/** An ISO time as the value of a datetime-local input, in East Africa Time. */
export function toStaffInput(value: unknown): string {
  const date = toDate(value);
  if (!date) return '';
  const shifted = new Date(date.getTime() + 3 * 60 * 60 * 1000);
  return shifted.toISOString().slice(0, 16);
}

/** A datetime-local value entered in East Africa Time, as an ISO time. */
export function fromStaffInput(value: string): string | null {
  const text = value.trim();
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?$/.test(text)) return null;
  const date = new Date(`${text.length === 16 ? `${text}:00` : text}${STAFF_UTC_OFFSET}`);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

export function titleize(value: unknown): string {
  return String(value ?? '')
    .split(/[_\s-]+/)
    .filter(Boolean)
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
    .join(' ');
}

export function shortId(value: unknown): string {
  const text = String(value ?? '');
  return text.length > 8 ? text.slice(0, 8) : text;
}
