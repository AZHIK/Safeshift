import { FormDialog } from '@/components/modal';
import { AddFleetDialog } from './add-fleet-dialog';
import { newFleetForm } from './add-fleet';
import { redirect } from 'next/navigation';
import { requireConfigurationPermission } from '@/lib/configuration/guard';
import { createClient } from '@/lib/supabase/server';
async function review(id: string, op: string, f: FormData) {
  'use server';
  await requireConfigurationPermission(op === 'verify' ? 'manage_fleets' : 'manage_commission');
  const db = await createClient();
  const { error } = await db.rpc('admin_review_fleet', {
    p_id: id,
    p_operation: op,
    p_rate: f.get('rate') || null,
    p_reason: f.get('reason'),
  });
  redirect(
    '/fleets?' +
      (error
        ? 'error=' + encodeURIComponent('Could not save fleet decision: ' + error.message)
        : 'ok=Fleet updated.'),
  );
}
/** "Add fleet": a new owner account and the fleet, through admin-fleet-create. */
export async function FleetOnboarding() {
  const db = await createClient();
  const { data } = await db.from('cities').select('id,name').eq('is_active', true).order('name');
  return (
    <div className="page-actions" style={{ marginBottom: 16 }}>
      <AddFleetDialog cities={data ?? []} newForm={newFleetForm} />
    </div>
  );
}
export function FleetReview({
  id,
  mayVerify,
  mayBill,
  rate,
}: {
  id: string;
  mayVerify: boolean;
  mayBill: boolean;
  rate: number | null;
}) {
  return (
    <>
      {mayVerify && (
        <form className="form" action={review.bind(null, id, 'verify')}>
          <label className="field">
            Verification evidence
            <input className="input" name="reason" minLength={3} required />
          </label>
          <button className="btn">Verify fleet</button>
        </form>
      )}
      {mayBill && (
        <FormDialog
          buttonClassName="btn btn-sm"
          title="Edit fleet commission"
          trigger="Edit commission"
        >
          <form className="form" action={review.bind(null, id, 'commission')}>
            <label className="field">
              Override percentage (leave blank for default)
              <input
                className="input"
                name="rate"
                type="number"
                min="0"
                max="100"
                step=".01"
                defaultValue={rate ?? ''}
              />
            </label>
            <label className="field">
              Reason
              <input name="reason" className="input" minLength={3} required />
            </label>
            <button className="btn btn-primary">Save billing terms</button>
          </form>
        </FormDialog>
      )}
    </>
  );
}
