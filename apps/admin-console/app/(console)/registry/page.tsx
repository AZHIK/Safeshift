import { loadEntityNames } from '@/lib/record-labels';
import { recordHref } from '@/lib/data-records';
import { FormDialog } from '@/components/modal';
import { PageHeader } from '@/components/page-header';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { requireConfigurationPermission } from '@/lib/configuration/guard';
import { createClient } from '@/lib/supabase/server';
import { formatDate, titleize } from '@/lib/format';
import { changeProviderRequest } from './actions';
import { RecordActions } from '@/components/record-actions';
async function request(form: FormData) {
  'use server';
  await changeProviderRequest(String(form.get('document')), String(form.get('kind')), null);
}
export default async function Registry({
  searchParams,
}: {
  searchParams: Promise<Record<string, string>>;
}) {
  await requireConfigurationPermission('verify_driver');
  const params = await searchParams;
  const db = await createClient();
  const [{ data, error }, current] = await Promise.all([
    db
      .from('provider_requests')
      .select('id,document_id,kind,status,provider_reference,created_at')
      .not('document_id', 'is', null)
      .order('created_at', { ascending: false })
      .limit(50),
    // Through the logged document function: a plain driver_documents query fails because its access log cannot be written in a read-only query.
    db.rpc('admin_driver_document_choices', { p_limit: 200, p_include: params.document || null }),
  ]);
  // Current documents to choose from, named by driver and document type; the one linked from a document page is always offered.
  const docs = (current.data ?? []) as {
    id: string;
    driver_id: string;
    document_type_id: string;
    document_number: string | null;
  }[];
  const names = await loadEntityNames({
    drivers: docs.map((d) => d.driver_id),
    document_types: docs.map((d) => d.document_type_id),
    driver_documents: (data ?? []).map((r) => r.document_id),
  });
  const docLabel = (d: (typeof docs)[number]) =>
    [
      names.drivers?.[d.driver_id] ?? 'Driver',
      names.document_types?.[d.document_type_id] ?? 'Document',
      d.document_number,
    ]
      .filter(Boolean)
      .join(' · ');
  return (
    <>
      <PageHeader
        records={['registry']}
        title="Identity registry checks"
        description="Queue checks for current driver documents. Results require a connected registry provider."
      />
      <Notice searchParams={params} />
      <div className="page-actions" style={{ marginBottom: 16 }}>
        <FormDialog
          title="Request a registry check"
          description="Checks a current driver document against the national registry."
          trigger="Request a check"
        >
          <form action={request} className="form">
            <label className="field">
              Driver document
              <select
                className="input"
                name="document"
                defaultValue={params.document ?? ''}
                required
              >
                <option value="" disabled>
                  {docs.length ? 'Choose a document' : 'No current documents'}
                </option>
                {docs.map((d) => (
                  <option key={d.id} value={d.id}>
                    {docLabel(d)}
                  </option>
                ))}
              </select>
            </label>
            <label className="field">
              Registry
              <select className="input" name="kind">
                <option value="national_id">National identity (NIDA in Tanzania)</option>
                <option value="driving_licence">Driving licence</option>
                <option value="tax_id">Tax identification (TIN)</option>
              </select>
            </label>
            <button className="btn btn-primary">Request check</button>
          </form>
        </FormDialog>
      </div>
      <h2>Recent checks</h2>
      {error ? (
        <p role="alert">Could not load checks.</p>
      ) : (
        <DataTable
          columns={['Document', 'Check', 'Status', 'Provider reference', 'Requested']}
          rows={(data ?? []).map((r) => [
            names.driver_documents?.[r.document_id] ?? r.document_id,
            titleize(r.kind),
            titleize(r.status),
            r.provider_reference ?? '—',
            formatDate(r.created_at),
          ])}
          actions={(data ?? []).map((r) => (
            <RecordActions
              key={r.id}
              table="provider_requests"
              id={r.id}
              items={[
                ...(r.status === 'awaiting_integration'
                  ? [
                      {
                        kind: 'form' as const,
                        label: 'Cancel check',
                        action: changeProviderRequest.bind(null, r.document_id, r.kind, r.id),
                        confirm: 'Cancel this registry check?',
                        danger: true,
                      },
                    ]
                  : []),
                ...(r.document_id
                  ? [
                      {
                        kind: 'link' as const,
                        label: 'Open document',
                        href: recordHref('driver_documents', r.document_id),
                      },
                    ]
                  : []),
              ]}
            />
          ))}
        />
      )}
    </>
  );
}
