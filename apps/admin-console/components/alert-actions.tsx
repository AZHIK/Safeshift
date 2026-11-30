import { acknowledgeAlertAction } from '@/app/actions/admin';
import type { AlertRow } from '@/lib/alerts';

import { ConfirmSubmit } from './confirm-submit';

/**
 * The visible buttons for one safety alert: Mark as seen for a new alert,
 * and Resolve alert (with a confirmation) while it is still active.
 *
 * Only rendered for staff who may change alerts (manage_incidents); the
 * action checks the same permission on the server.
 */
export function AlertActions({
  alert,
  returnTo,
  compact = false,
}: {
  alert: Pick<AlertRow, 'id' | 'status'>;
  returnTo: string;
  compact?: boolean;
}) {
  const size = compact ? ' btn-sm' : '';
  if (alert.status !== 'open' && alert.status !== 'acknowledged') return null;
  return (
    <div className="row-actions">
      {alert.status === 'open' ? (
        <form action={acknowledgeAlertAction}>
          <input type="hidden" name="alert_id" value={alert.id} />
          <input type="hidden" name="status" value="acknowledged" />
          <input type="hidden" name="return_to" value={returnTo} />
          <button className={`btn btn-primary${size}`} type="submit">
            Mark as seen
          </button>
        </form>
      ) : null}
      <form action={acknowledgeAlertAction}>
        <input type="hidden" name="alert_id" value={alert.id} />
        <input type="hidden" name="status" value="resolved" />
        <input type="hidden" name="return_to" value={returnTo} />
        <ConfirmSubmit
          className={`btn${size}`}
          message="Resolve this alert? Only do this when the person is safe and nothing more is needed."
        >
          Resolve alert
        </ConfirmSubmit>
      </form>
    </div>
  );
}
