import { loadEntityNames } from '@/lib/record-labels';
import Link from 'next/link';
import { FormDialog } from '@/components/modal';
import { PageHeader } from '@/components/page-header';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { requireArea } from '@/lib/guard';
import { formatMoney, formatDate } from '@/lib/format';
import { createClient } from '@/lib/supabase/server';
import { prepareInvoice } from './actions';
import { RecordActions } from '@/components/record-actions';
export default async function Invoices({
  searchParams,
}: {
  searchParams: Promise<Record<string, string>>;
}) {
  await requireArea('invoices');
  const db = await createClient(),
    { permissions } = await getCallerPermissions();
  const [list, accounts, completed] = await Promise.all([
    db
      .from('invoices')
      .select('id,invoice_number,status,total,currency_code,created_at')
      .order('created_at', { ascending: false })
      .limit(50),
    db.rpc('admin_billable_accounts'),
    permissions.has('manage_invoices')
      ? db
          .from('jobs')
          .select('id,completed_at,final_amount,final_currency_code,customer_id')
          .eq('status', 'completed')
          .order('completed_at', { ascending: false })
          .limit(200)
      : Promise.resolve({
          data: [] as {
            id: string;
            completed_at: string | null;
            final_amount: number | null;
            final_currency_code: string | null;
            customer_id: string;
          }[],
        }),
  ]);
  // Recently completed jobs, named by when, for whom and how much; the database checks the rest (membership, territory, not yet billed).
  const jobs = completed.data ?? [];
  const names = await loadEntityNames({ profiles: jobs.map((j) => j.customer_id) });
  const jobLabel = (j: (typeof jobs)[number]) =>
    [
      formatDate(j.completed_at),
      names.profiles?.[j.customer_id] ?? 'Customer',
      j.final_amount != null ? formatMoney(j.final_amount, j.final_currency_code) : null,
    ]
      .filter(Boolean)
      .join(' · ');
  const select = (
    <label className="field">
      Business account
      <select required className="input" defaultValue="" name="account">
        <option value="" disabled>
          Select account
        </option>
        {(accounts.data ?? []).map((a: { id: string; name: string }) => (
          <option value={a.id} key={a.id}>
            {a.name}
          </option>
        ))}
      </select>
    </label>
  );
  return (
    <>
      <PageHeader
        records={['invoices']}
        title="Business invoices"
        description="Review completed business jobs, issue invoices and track fiscal receipts."
      />
      <Notice searchParams={await searchParams} />
      {permissions.has('manage_invoices') && (
        <div className="page-actions" style={{ marginBottom: 16 }}>
          <FormDialog
            title="Prepare an invoice"
            description="Collects a business account's completed jobs in a date range into a draft invoice."
            trigger="Prepare invoice"
          >
            <form action={prepareInvoice} className="form">
              {select}
              <label className="field">
                From (UTC)
                <input type="date" className="input" name="start" required />
              </label>
              <label className="field">
                Through (UTC)
                <input type="date" className="input" name="end" required />
              </label>
              <button className="btn btn-primary">Generate draft</button>
            </form>
          </FormDialog>
          <FormDialog
            buttonClassName="btn"
            title="Allocate a one-off business job"
            trigger="Allocate a job"
          >
            <form action={prepareInvoice} className="form">
              {select}
              <label className="field">
                Completed job
                <select className="input" name="job" required defaultValue="">
                  <option value="" disabled>
                    {jobs.length ? 'Choose a completed job' : 'No completed jobs'}
                  </option>
                  {jobs.map((j) => (
                    <option key={j.id} value={j.id}>
                      {jobLabel(j)}
                    </option>
                  ))}
                </select>
                <span className="small muted">
                  The most recent 200 completed jobs. A job already billed is refused.
                </span>
              </label>
              <label className="field">
                Billing evidence
                <input className="input" name="reason" minLength={3} required />
              </label>
              <button className="btn btn-primary">Allocate job</button>
            </form>
          </FormDialog>
        </div>
      )}
      <h2>Recent invoices</h2>
      {list.error ? (
        <p role="alert">Could not load invoices.</p>
      ) : (
        <DataTable
          columns={['Number', 'Status', 'Total', 'Created']}
          rows={(list.data ?? []).map((i) => [
            <Link key={i.id} href={'/invoices/' + i.id}>
              {i.invoice_number}
            </Link>,
            i.status,
            formatMoney(i.total, i.currency_code),
            formatDate(i.created_at),
          ])}
          actions={(list.data ?? []).map((i) => (
            <RecordActions key={i.id} table="invoices" id={i.id} viewHref={'/invoices/' + i.id} />
          ))}
        />
      )}
    </>
  );
}
