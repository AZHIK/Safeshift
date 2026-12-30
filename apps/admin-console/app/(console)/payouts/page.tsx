import { friendlyError } from '@/lib/errors';
import { FormDialog } from '@/components/modal';
import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { formatDate, formatMoney, titleize } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { tone } from '@/lib/money/money';
import { createClient } from '@/lib/supabase/server';

import { createPayoutBatchAction, resolvePayoutAction, resolveWithdrawalAction } from './actions';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

type Batch = {
  id: string;
  period_start: string;
  period_end: string;
  status: string;
  total_amount: number;
  currency_code: string;
  driver_count: number;
  created_at: string;
  countries: { name?: string } | null;
};
type Attention = {
  id: string;
  batch_id: string | null;
  driver_id: string;
  net_amount: number;
  currency_code: string;
  status: string;
  hold_reason: string | null;
  failure_reason: string | null;
  order_reference: string | null;
};

type Withdrawal = {
  id: string;
  profile_id: string;
  fleet_id: string | null;
  amount: number;
  currency_code: string;
  phone: string;
  status: string;
  order_reference: string;
  failure_reason: string | null;
  created_at: string;
};

/** A withdrawal still open after this long needs a person to check it. */
const STUCK_AFTER_MS = 30 * 60 * 1000;

function stuck(w: Withdrawal): boolean {
  return (
    (w.status === 'pending' || w.status === 'processing') &&
    Date.now() - new Date(w.created_at).getTime() > STUCK_AFTER_MS
  );
}

/** Last full Monday–Sunday week, as YYYY-MM-DD. */
function lastWeek(): { from: string; to: string } {
  const today = new Date();
  const day = (today.getUTCDay() + 6) % 7; // Monday = 0
  const end = new Date(
    Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate() - day - 1),
  );
  const start = new Date(end);
  start.setUTCDate(end.getUTCDate() - 6);
  const iso = (d: Date) => d.toISOString().slice(0, 10);
  return { from: iso(start), to: iso(end) };
}

/** Payouts still processing since before this moment need a look. */
function stuckBefore(): string {
  return new Date(Date.now() - STUCK_AFTER_MS).toISOString();
}

export default async function PayoutsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('payouts');
  const params = await searchParams;
  const supabase = await createClient();

  const [
    { data: batches, error: batchError },
    { data: attention },
    { data: countries },
    { data: withdrawalRows },
  ] = await Promise.all([
    supabase
      .from('payout_batches')
      .select(
        'id, period_start, period_end, status, total_amount, currency_code, driver_count, created_at, countries(name)',
      )
      .order('period_end', { ascending: false })
      .limit(50),
    supabase
      .from('payouts')
      .select(
        'id, batch_id, driver_id, net_amount, currency_code, status, hold_reason, failure_reason, order_reference',
      )
      .or(`status.in.(on_hold,failed),and(status.eq.processing,updated_at.lt.${stuckBefore()})`)
      .order('updated_at', { ascending: false })
      .limit(50),
    supabase.from('countries').select('id, name').eq('is_active', true).order('name'),
    supabase
      .from('wallet_withdrawals')
      .select(
        'id, profile_id, fleet_id, amount, currency_code, phone, status, order_reference, failure_reason, created_at',
      )
      .order('created_at', { ascending: false })
      .limit(50),
  ]);

  const week = lastWeek();
  const needs = (attention ?? []) as Attention[];
  const withdrawals = (withdrawalRows ?? []) as Withdrawal[];

  return (
    <>
      <PageHeader
        records={['payouts', 'transfers']}
        title="Payouts"
        description="Driver settlements. Build a batch for a period, review it, then pay."
      />
      <Notice searchParams={params} />
      {batchError ? (
        <div className="notice notice-error">{friendlyError(batchError.message)}</div>
      ) : null}

      <div className="split">
        <div className="section-stack">
          {needs.length > 0 ? (
            <div className="card">
              <div className="card-pad" style={{ paddingBottom: 0 }}>
                <h2 className="card-title">Needs attention ({needs.length})</h2>
                <p className="card-sub">
                  Held or failed payouts, and ones the gateway has not confirmed after 30 minutes.
                  Drivers are waiting for these.
                </p>
              </div>
              <DataTable
                columns={['Status', 'Net', 'Why']}
                rows={needs.map((p) => [
                  <span key="s" className={`badge badge-${tone(p.status)}`}>
                    {titleize(p.status)}
                  </span>,
                  formatMoney(p.net_amount, p.currency_code),
                  <span key="w" className="small">
                    {p.hold_reason ??
                      p.failure_reason ??
                      (p.status === 'processing' ? 'Not confirmed by the gateway' : '—')}
                  </span>,
                ])}
                actions={needs.map((p) =>
                  p.status === 'processing' ? (
                    <FormDialog
                      key={p.id}
                      description={`Check ${p.order_reference ?? 'this payout'} in the provider dashboard first. Marking a delivered payout as failed lets it be paid twice.`}
                      title="Resolve payout"
                      trigger="Resolve"
                    >
                      <form action={resolvePayoutAction} className="form">
                        <input name="payout_id" type="hidden" value={p.id} />
                        <label className="field">
                          Did the money arrive?
                          <select className="input" name="outcome" required>
                            <option value="succeeded">Yes, delivered</option>
                            <option value="failed">No, allow it to be sent again</option>
                          </select>
                        </label>
                        <label className="field">
                          Note
                          <input className="input" name="note" maxLength={500} />
                        </label>
                        <button className="btn btn-primary" type="submit">
                          Save
                        </button>
                      </form>
                    </FormDialog>
                  ) : (
                    <RecordActions
                      key={p.id}
                      table="payouts"
                      id={p.id}
                      viewHref={p.batch_id ? `/payouts/${p.batch_id}` : undefined}
                      items={
                        p.driver_id
                          ? [
                              {
                                kind: 'link',
                                label: 'Open driver',
                                href: `/drivers/${p.driver_id}`,
                              },
                            ]
                          : []
                      }
                    />
                  ),
                )}
              />
            </div>
          ) : null}

          <div className="card">
            <div className="card-pad" style={{ paddingBottom: 0 }}>
              <h2 className="card-title">Wallet withdrawals</h2>
              <p className="card-sub">
                Drivers and fleet owners cashing out to mobile money. One still open after 30
                minutes needs checking in the provider dashboard.
              </p>
            </div>
            <DataTable
              columns={['Date', 'Amount', 'Phone', 'Reference', 'Status']}
              empty="No withdrawals yet."
              rows={withdrawals.map((w) => [
                <span key="d" className="small nowrap">
                  {formatDate(w.created_at)}
                </span>,
                formatMoney(w.amount, w.currency_code),
                w.phone,
                <span key="r" className="small">
                  {w.order_reference}
                </span>,
                <span
                  key="s"
                  className={`badge badge-${stuck(w) ? 'amber' : tone(w.status)}`}
                  title={w.failure_reason ?? undefined}
                >
                  {stuck(w) ? 'Check' : titleize(w.status)}
                </span>,
              ])}
              actions={withdrawals.map((w) =>
                stuck(w) ? (
                  <FormDialog
                    key={w.id}
                    description={`Check ${w.order_reference} in the provider dashboard. Marking it failed returns ${formatMoney(w.amount, w.currency_code)} to the wallet.`}
                    title="Resolve withdrawal"
                    trigger="Resolve"
                  >
                    <form action={resolveWithdrawalAction} className="form">
                      <input name="withdrawal_id" type="hidden" value={w.id} />
                      <label className="field">
                        Did the money arrive?
                        <select className="input" name="outcome" required>
                          <option value="succeeded">Yes, delivered</option>
                          <option value="failed">No, return it to the wallet</option>
                        </select>
                      </label>
                      <label className="field">
                        Note
                        <input className="input" name="note" maxLength={500} />
                      </label>
                      <button className="btn btn-primary" type="submit">
                        Save
                      </button>
                    </form>
                  </FormDialog>
                ) : (
                  <Link
                    key={w.id}
                    className="small"
                    href={w.fleet_id ? '/fleets' : `/drivers/${w.profile_id}`}
                  >
                    {w.fleet_id ? 'Fleet' : 'Driver'}
                  </Link>
                ),
              )}
            />
          </div>

          <div className="card">
            <div className="card-pad" style={{ paddingBottom: 0 }}>
              <h2 className="card-title">Batches</h2>
            </div>
            <DataTable
              columns={['Period', 'Country', 'Status', 'Drivers', 'Total', 'Created']}
              empty="No payout batches yet."
              actions={((batches ?? []) as unknown as Batch[]).map((b) => (
                <RecordActions
                  key={b.id}
                  table="payout_batches"
                  id={b.id}
                  viewHref={`/payouts/${b.id}`}
                />
              ))}
              rows={((batches ?? []) as unknown as Batch[]).map((b) => [
                <Link key="p" href={`/payouts/${b.id}`} className="nowrap">
                  {formatDate(b.period_start)} –{' '}
                  {formatDate(new Date(new Date(b.period_end).getTime() - 1).toISOString())}
                </Link>,
                b.countries?.name ?? '—',
                <span key="s" className={`badge badge-${tone(b.status)}`}>
                  {titleize(b.status)}
                </span>,
                b.driver_count,
                formatMoney(b.total_amount, b.currency_code),
                <span key="c" className="small nowrap">
                  {formatDate(b.created_at)}
                </span>,
              ])}
            />
          </div>
        </div>

        <div className="card card-pad">
          <h2 className="card-title">New batch</h2>
          <p className="card-sub">
            Collects every driver&apos;s net earnings from completed, unrefunded jobs in the period,
            up to what is still in their wallet (drivers may have withdrawn some already). Each
            driver and period can only be paid once.
          </p>
          <FormDialog
            description="Collects every driver's net earnings from completed, unrefunded jobs in the period."
            title="Build a payout batch"
            trigger="New batch"
          >
            <form action={createPayoutBatchAction} className="form">
              <label className="field">
                Country
                <select className="input" name="country_id" required>
                  {(countries ?? []).map((c) => (
                    <option key={String(c.id)} value={String(c.id)}>
                      {String(c.name)}
                    </option>
                  ))}
                </select>
              </label>
              <div className="form-grid">
                <label className="field">
                  From
                  <input
                    className="input"
                    type="date"
                    name="period_start"
                    defaultValue={week.from}
                    required
                  />
                </label>
                <label className="field">
                  To (inclusive)
                  <input
                    className="input"
                    type="date"
                    name="period_end"
                    defaultValue={week.to}
                    required
                  />
                </label>
              </div>
              <button className="btn btn-primary" type="submit">
                Build batch
              </button>
            </form>
          </FormDialog>
        </div>
      </div>
    </>
  );
}
