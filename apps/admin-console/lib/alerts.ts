/**
 * Safety alerts (public.trip_alerts): their plain names and the order staff
 * should see them in.
 *
 * Types are 'sos', 'emergency' and 'safety_check'. A safety check is the
 * routine "are you OK?" prompt, so it is not an SOS and is never counted as
 * one. Statuses are 'open' (nobody has seen it), 'acknowledged' (seen, still
 * active), 'resolved' and 'cancelled'.
 */

export const SOS_TYPES = ['sos', 'emergency'] as const;

export type AlertRow = {
  id: string;
  alert_type: string;
  status: string;
  created_at: string;
  job_id?: string | null;
  profile_id?: string | null;
  details?: string | null;
  acknowledged_by?: string | null;
  acknowledged_at?: string | null;
};

const TYPE_LABELS: Record<string, string> = {
  sos: 'SOS',
  emergency: 'Emergency',
  safety_check: 'Safety check',
};

const STATUS_LABELS: Record<string, string> = {
  open: 'New alert',
  acknowledged: 'Seen, still active',
  resolved: 'Resolved',
  cancelled: 'Cancelled',
};

export function alertTypeLabel(type: string): string {
  return TYPE_LABELS[type] ?? type.replaceAll('_', ' ');
}

export function alertStatusLabel(status: string): string {
  return STATUS_LABELS[status] ?? status.replaceAll('_', ' ');
}

export function isSos(alert: Pick<AlertRow, 'alert_type'>): boolean {
  return (SOS_TYPES as readonly string[]).includes(alert.alert_type);
}

/** 0 = new SOS, 1 = other new alert, 2 = seen SOS, 3 = other seen alert. */
function rank(alert: AlertRow): number {
  const unseen = alert.status === 'open';
  return (unseen ? 0 : 2) + (isSos(alert) ? 0 : 1);
}

/**
 * Orders alerts for the short list on Home and the safety desk.
 *
 * New emergencies come first, oldest first, so an emergency that has waited
 * longest cannot be pushed out of view by newer routine checks. Seen alerts
 * follow, newest first. Sort before choosing how many to show.
 */
export function sortAlerts<T extends AlertRow>(alerts: T[]): T[] {
  return [...alerts].sort((a, b) => {
    const byRank = rank(a) - rank(b);
    if (byRank !== 0) return byRank;
    const byTime = Date.parse(a.created_at) - Date.parse(b.created_at);
    return a.status === 'open' ? byTime : -byTime;
  });
}
