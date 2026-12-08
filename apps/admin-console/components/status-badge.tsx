import { titleize } from '@/lib/format';

const tones: Record<string, string> = {
  active: 'green',
  verified: 'green',
  approved: 'green',
  completed: 'green',
  resolved: 'green',
  paid: 'green',
  delivered: 'green',
  enabled: 'green',
  pending: 'amber',
  in_review: 'amber',
  investigating: 'amber',
  waiting_customer: 'amber',
  acknowledged: 'amber',
  processing: 'amber',
  open: 'red',
  rejected: 'red',
  failed: 'red',
  cancelled: 'gray',
  closed: 'gray',
  paused: 'gray',
  disabled: 'gray',
  urgent: 'red',
  high: 'red',
  critical: 'red',
  medium: 'amber',
  low: 'blue',
};

/** Plain words for statuses whose stored name does not read well. */
const labels: Record<string, string> = {
  waiting_customer: 'Waiting for the customer',
  in_progress: 'In progress',
};

export function statusLabel(value: unknown): string {
  const text = String(value ?? 'unknown');
  return labels[text] ?? titleize(text);
}

export function StatusBadge({ value, label }: { value: unknown; label?: string }) {
  const text = String(value ?? 'unknown');
  return (
    <span className={`badge badge-${tones[text] ?? 'blue'}`}>{label ?? statusLabel(text)}</span>
  );
}
