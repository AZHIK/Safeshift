import { randomUUID } from 'node:crypto';

import { DataTable } from '@/components/data-table';
import { MetricCard } from '@/components/metric-card';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate, formatMoney, titleize } from '@/lib/format';

import { topUpFleetWalletAction, withdrawFleetWalletAction } from '../actions';
import { FleetTabs } from '../fleet-tabs';

export const dynamic = 'force-dynamic';

type Summary = {
  profile_id: string;
  currency_code: string;
  balance: number;
  is_frozen: boolean;
  withdrawable?: number;
  withdrawal_in_progress?: boolean;
  can_withdraw?: boolean;
};
type Withdrawal = {
  id: string;
  amount: number;
  currency_code: string;
  status: string;
  phone: string;
  created_at: string;
  failure_reason: string | null;
};
type Entry = {
  id: number;
  transaction_type: string;
  amount: number;
  description: string | null;
  created_at: string;
};
type Topup = {
  id: string;
  amount: number;
  currency_code: string;
  status: string;
  phone: string;
  created_at: string;
  failure_reason: string | null;
  payment_providers: { name?: string } | null;
};

/**
 * The fleet wallet. When a fleet driver is paid in cash, SafeShift's
 * commission is taken from here, so the owner keeps it topped up; the owner
 * can also withdraw from it to mobile money.
 */
export default async function FleetWalletPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const sp = await searchParams;
  const ctx = await fleetContext(sp);
  const { data: summaryRows, error } = await ctx.supabase.rpc('my_wallet_summary', {
    p_fleet_id: ctx.fleetId,
  });
  const summary = ((summaryRows ?? []) as Summary[])[0];
  const currency = summary?.currency_code ?? 'TZS';
  const money = (value: number) => formatMoney(value, currency);

  const [{ data: entries }, { data: topups }, { data: fleet }, { data: withdrawals }] =
    await Promise.all([
      summary
        ? ctx.supabase
            .from('wallet_transactions')
            .select(
              'id, transaction_type, amount, description, created_at, wallets!inner(profile_id)',
            )
            .eq('wallets.profile_id', summary.profile_id)
            .order('created_at', { ascending: false })
            .limit(50)
        : Promise.resolve({ data: [] }),
      ctx.supabase
        .from('wallet_topups')
        .select(
          'id, amount, currency_code, status, phone, created_at, failure_reason, payment_providers(name)',
        )
        .eq('fleet_id', ctx.fleetId)
        .order('created_at', { ascending: false })
        .limit(20),
      ctx.supabase.from('fleets').select('payout_phone').eq('id', ctx.fleetId).maybeSingle(),
      ctx.supabase
        .from('wallet_withdrawals')
        .select('id, amount, currency_code, status, phone, created_at, failure_reason')
        .eq('fleet_id', ctx.fleetId)
        .order('created_at', { ascending: false })
        .limit(20),
    ]);

  const back = fleetHref('/fleet/wallet', ctx.query);
  const balance = Number(summary?.balance ?? 0);
  const withdrawable = Number(summary?.withdrawable ?? 0);

  return (
    <>
      <PageHeader
        title="Wallet"
        description="SafeShift’s commission on cash trips is taken from this wallet. Top it up with mobile money, or withdraw what you don’t need."
      />
      <FleetTabs
        current="/fleet/wallet"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      {error ? (
        <div className="notice notice-error">{friendlyError(error.message)}</div>
      ) : (
        <div className="section-stack">
          <div className="grid grid-4">
            <MetricCard
              label="Balance"
              value={money(balance)}
              note={balance < 0 ? 'Commission owed on cash trips' : undefined}
            />
            {summary?.can_withdraw ? (
              <MetricCard
                label="Available to withdraw"
                value={money(withdrawable)}
                note={summary.withdrawal_in_progress ? 'A withdrawal is on its way' : undefined}
              />
            ) : null}
          </div>
          {summary?.is_frozen ? (
            <div className="notice notice-error">
              This wallet is frozen. Contact SafeShift support.
            </div>
          ) : null}

          <form action={topUpFleetWalletAction} className="card card-pad form-row">
            <input name="fleet_id" type="hidden" value={ctx.fleetId} />
            <input name="back" type="hidden" value={back} />
            <input name="idempotency_key" type="hidden" value={randomUUID()} />
            <label className="field">
              Amount ({currency})
              <input
                className="input"
                inputMode="numeric"
                min={1000}
                name="amount"
                required
                step={1}
                type="number"
              />
            </label>
            <label className="field">
              Mobile money number
              <input
                className="input"
                defaultValue={fleet?.payout_phone ?? ''}
                name="phone"
                placeholder="255712345678"
                required
                type="tel"
              />
            </label>
            <button className="btn btn-primary" type="submit">
              Top up
            </button>
          </form>

          {summary?.can_withdraw && withdrawable >= 1000 && !summary.withdrawal_in_progress ? (
            <form action={withdrawFleetWalletAction} className="card card-pad form-row">
              <input name="fleet_id" type="hidden" value={ctx.fleetId} />
              <input name="back" type="hidden" value={back} />
              <input name="idempotency_key" type="hidden" value={randomUUID()} />
              <label className="field">
                Withdraw ({currency})
                <input
                  className="input"
                  inputMode="numeric"
                  max={Math.min(Math.floor(withdrawable), 5_000_000)}
                  min={1000}
                  name="amount"
                  required
                  step={1}
                  type="number"
                />
              </label>
              <label className="field">
                Send to
                <input
                  className="input"
                  defaultValue={fleet?.payout_phone ?? ''}
                  name="phone"
                  placeholder="255712345678"
                  required
                  type="tel"
                />
              </label>
              <button className="btn" type="submit">
                Withdraw
              </button>
            </form>
          ) : null}

          <h2 className="section-title">Withdrawals</h2>
          <DataTable
            columns={['Date', 'Amount', 'Phone', 'Status']}
            empty="No withdrawals yet."
            rows={((withdrawals ?? []) as unknown as Withdrawal[]).map((w) => [
              formatDate(w.created_at),
              formatMoney(w.amount, w.currency_code),
              w.phone,
              <span key="s" title={w.failure_reason ?? undefined}>
                <StatusBadge value={w.status} />
              </span>,
            ])}
          />

          <h2 className="section-title">Top-ups</h2>
          <DataTable
            columns={['Date', 'Amount', 'Phone', 'Provider', 'Status']}
            empty="No top-ups yet."
            rows={((topups ?? []) as unknown as Topup[]).map((t) => [
              formatDate(t.created_at),
              formatMoney(t.amount, t.currency_code),
              t.phone,
              t.payment_providers?.name ?? '—',
              <span key="s" title={t.failure_reason ?? undefined}>
                <StatusBadge value={t.status} />
              </span>,
            ])}
          />

          <h2 className="section-title">Activity</h2>
          <DataTable
            columns={['Date', 'What', 'Amount']}
            empty="No wallet activity yet."
            rows={((entries ?? []) as unknown as Entry[]).map((e) => [
              formatDate(e.created_at),
              e.description ?? titleize(e.transaction_type),
              money(Number(e.amount)),
            ])}
          />
        </div>
      )}
    </>
  );
}
