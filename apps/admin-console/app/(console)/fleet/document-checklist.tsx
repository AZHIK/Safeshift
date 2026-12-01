import { DataTable } from '@/components/data-table';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import type { FleetContext } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

export type ChecklistRow = {
  document_type_id: string;
  code: string;
  name: string;
  is_required: boolean;
  has_expiry: boolean;
  document_id: string | null;
  document_number: string | null;
  expires_at: string | null;
  verification_status: string | null;
  rejection_reason: string | null;
  is_missing: boolean;
};

export async function loadChecklist(
  ctx: FleetContext,
  kind: 'driver' | 'vehicle',
  subjectId: string,
) {
  const { data, error } = await ctx.supabase.rpc('fleet_document_checklist', {
    p_fleet: ctx.fleetId,
    p_kind: kind,
    p_subject: subjectId,
  });
  return {
    rows: (data ?? []) as ChecklistRow[],
    error: error ? friendlyError(error.message) : null,
  };
}

/** Every catalogue document for the driver or vehicle, and where each stands. */
export function DocumentChecklist({ rows, error }: { rows: ChecklistRow[]; error: string | null }) {
  if (error) return <div className="notice notice-error">{error}</div>;
  const today = new Date().toISOString().slice(0, 10);
  const missing = rows.filter((r) => r.is_required && r.is_missing);
  return (
    <>
      {missing.length ? (
        <div className="notice notice-error" role="status" style={{ marginBottom: 10 }}>
          SafeShift cannot approve this until these are uploaded and valid:{' '}
          {missing.map((r) => r.name).join(', ')}.
        </div>
      ) : rows.some((r) => r.is_required) ? (
        <div className="notice notice-ok" role="status" style={{ marginBottom: 10 }}>
          Every required document is on file.
        </div>
      ) : null}
      <DataTable
        columns={['Document', 'Status', 'Number', 'Expires']}
        empty="No document types are set up for this country."
        rows={rows.map((r) => {
          const expired = Boolean(r.expires_at && r.expires_at < today);
          return [
            <div key="n">
              {r.name}
              <div className="small muted">{r.is_required ? 'Required' : 'Optional'}</div>
            </div>,
            !r.document_id ? (
              <StatusBadge
                key="s"
                value={r.is_required ? 'open' : 'disabled'}
                label="Not uploaded"
              />
            ) : expired ? (
              <StatusBadge key="s" value="rejected" label="Expired" />
            ) : (
              <div key="s">
                <StatusBadge value={r.verification_status} />
                {r.rejection_reason ? <div className="small">{r.rejection_reason}</div> : null}
              </div>
            ),
            r.document_number ?? '—',
            r.expires_at
              ? formatDate(r.expires_at)
              : r.has_expiry && r.document_id
                ? 'Not given'
                : '—',
          ];
        })}
      />
    </>
  );
}
