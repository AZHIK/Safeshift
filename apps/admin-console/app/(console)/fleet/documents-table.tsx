import { DataTable } from '@/components/data-table';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import type { FleetContext } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

type FleetDocument = {
  id: string;
  document_type: string;
  document_number: string | null;
  issued_at: string | null;
  expires_at: string | null;
  file_path: string;
  verification_status: string;
  rejection_reason: string | null;
  is_current: boolean;
  created_at: string;
};

/** A driver's or vehicle's documents, newest first, with a link to view each file. */
export async function DocumentsTable({
  ctx,
  kind,
  subjectId,
}: {
  ctx: FleetContext;
  kind: 'driver' | 'vehicle';
  subjectId: string;
}) {
  const { data, error } = await ctx.supabase.rpc('fleet_documents', {
    p_fleet: ctx.fleetId,
    p_kind: kind,
    p_subject: subjectId,
  });
  if (error) return <div className="notice notice-error">{friendlyError(error.message)}</div>;
  const documents = (data ?? []) as FleetDocument[];
  const bucket = kind === 'driver' ? 'driver-documents' : 'vehicle-documents';
  const { data: signed } = documents.length
    ? await ctx.supabase.storage.from(bucket).createSignedUrls(
        documents.map((d) => d.file_path),
        600,
      )
    : { data: [] };
  const urls = new Map((signed ?? []).map((s) => [s.path, s.signedUrl]));
  const today = new Date().toISOString().slice(0, 10);

  return (
    <DataTable
      columns={['Document', 'Number', 'Expires', 'Status', 'Uploaded']}
      empty="No documents uploaded yet."
      rows={documents.map((doc) => [
        <div key="t">
          {doc.document_type}
          {!doc.is_current ? <div className="small muted">Replaced</div> : null}
        </div>,
        doc.document_number ?? '—',
        <span
          key="e"
          style={doc.expires_at && doc.expires_at < today ? { color: 'var(--red)' } : undefined}
        >
          {doc.expires_at ? formatDate(doc.expires_at) : '—'}
          {doc.expires_at && doc.expires_at < today ? ' (expired)' : ''}
        </span>,
        <div key="s">
          <StatusBadge value={doc.verification_status} />
          {doc.rejection_reason ? <div className="small">{doc.rejection_reason}</div> : null}
        </div>,
        <span className="small muted" key="u">
          {formatDate(doc.created_at)}
        </span>,
      ])}
      actions={documents.map((doc) =>
        urls.get(doc.file_path) ? (
          <a
            className="btn btn-sm"
            href={urls.get(doc.file_path)!}
            key={doc.id}
            rel="noreferrer"
            target="_blank"
          >
            View
          </a>
        ) : (
          <span key={doc.id} />
        ),
      )}
    />
  );
}
