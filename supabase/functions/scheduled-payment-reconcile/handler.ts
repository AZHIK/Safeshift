/**
 * scheduled-payment-reconcile: finishes money requests whose webhook was lost.
 *
 * Every open job payment, wallet top-up, withdrawal and payout is looked up at
 * Snippe and finished through the same database functions
 * the webhooks use, which ignore a repeated answer.
 */
import { type AuthDeps, defaultAuthDeps, requireServiceRole } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { RequestLogger } from '../_shared/logger.ts';
import {
  type GatewayStatus,
  type PaymentGateway,
  paymentGateway,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface PaymentReconcileDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
  now?: () => number;
}

const MINUTE = 60_000;
/** The app itself asks during the first minute. */
const RECHECK_AFTER_MS = MINUTE;
const LOOK_BACK_MS = 7 * 24 * 60 * MINUTE;
/** A prompt lives 10 minutes; after a day an unanswered one is given up. */
const GIVE_UP_AFTER_MS = 24 * 60 * MINUTE;
const PER_KIND = 100;
/** Stop starting new lookups here, so the function ends before its time limit. */
const TIME_BUDGET_MS = 45_000;

type Outcome = 'succeeded' | 'failed' | 'cancelled';

interface Row {
  id: string;
  provider_reference: string | null;
  created_at: string;
  payment_providers: { code?: string } | null;
}

interface Kind {
  name: 'payments' | 'topups' | 'withdrawals' | 'payouts';
  table: string;
  columns: string;
  statusColumn: string;
  open: string[];
  /** Collections may be given up; money that may have left never is. */
  outgoing: boolean;
  finish: (row: Row, status: Outcome, reason: string | null) => [string, Record<string, unknown>];
}

const KINDS: Kind[] = [
  {
    name: 'payments',
    table: 'payments',
    columns: 'id, provider_reference, created_at, payment_providers(code)',
    statusColumn: 'provider_status',
    open: ['pending'],
    outgoing: false,
    finish: (row, status) => [
      'job_pay_complete',
      { p_payment_id: row.id, p_provider_reference: '', p_provider_status: status },
    ],
  },
  {
    name: 'topups',
    table: 'wallet_topups',
    columns: 'id, provider_reference, created_at, payment_providers(code)',
    statusColumn: 'status',
    open: ['pending'],
    outgoing: false,
    finish: (row, status, reason) => [
      'wallet_topup_complete',
      {
        p_topup_id: row.id,
        p_provider_reference: '',
        p_status: status,
        p_failure_reason: reason,
      },
    ],
  },
  {
    name: 'withdrawals',
    table: 'wallet_withdrawals',
    columns: 'id, provider_reference, created_at, payment_providers(code)',
    statusColumn: 'status',
    open: ['pending', 'processing'],
    outgoing: true,
    finish: (row, status, reason) => [
      'wallet_withdrawal_complete',
      {
        p_withdrawal_id: row.id,
        p_provider_reference: '',
        p_status: status,
        p_failure_reason: reason,
      },
    ],
  },
  {
    name: 'payouts',
    table: 'payouts',
    columns: 'id, provider_reference, created_at:updated_at, payment_providers(code)',
    statusColumn: 'status',
    open: ['processing'],
    outgoing: true,
    finish: (row, status, reason) => [
      'payout_finish',
      { p_payout_id: row.id, p_provider_reference: '', p_status: status, p_reason: reason },
    ],
  },
];

/** Snippe's own id. Without one the request's answer was lost: nothing to ask. */
function lookupReference(row: Row): string | null {
  const known = row.provider_reference;
  return known && !known.startsWith('init:') ? known : null;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PaymentReconcileDeps = {},
): Promise<Response> {
  await requireServiceRole(req, deps.auth ?? defaultAuthDeps());
  const service = deps.service ?? serviceClient();
  const now = deps.now ?? (() => Date.now());
  const logger = new RequestLogger('scheduled-payment-reconcile', ctx.requestId);
  const startedAt = now();

  const gateways = new Map<string, Promise<PaymentGateway>>();
  const gatewayFor = (code: string) => {
    let gateway = gateways.get(code);
    if (!gateway) {
      gateway = deps.gateway ? deps.gateway(code) : paymentGateway(code, ctx.requestId);
      gateways.set(code, gateway);
    }
    return gateway;
  };

  const counts = { checked: 0, finished: 0, still_open: 0, errors: 0 };

  for (const kind of KINDS) {
    const ageColumn = kind.name === 'payouts' ? 'updated_at' : 'created_at';
    let query = service.from(kind.table).select(kind.columns).in(kind.statusColumn, kind.open);
    if (kind.name === 'payments') query = query.eq('payment_type', 'charge');
    const { data, error } = await query
      .gt(ageColumn, new Date(startedAt - LOOK_BACK_MS).toISOString())
      .order(ageColumn, { ascending: false })
      .limit(PER_KIND);
    if (error) throw error;

    for (const row of (data ?? []) as unknown as Row[]) {
      const age = startedAt - new Date(row.created_at).getTime();
      if (age < RECHECK_AFTER_MS) continue;
      if (now() - startedAt > TIME_BUDGET_MS) return success({ ...counts, out_of_time: true });
      counts.checked += 1;

      // One bad row must not stop the others.
      try {
        const code = row.payment_providers?.code;
        if (!code) throw new Error('no payment provider');
        const gateway = await gatewayFor(code);
        const reference = lookupReference(row);
        let status: GatewayStatus = 'pending';
        if (reference && kind.outgoing && gateway.confirmPayout) {
          status = await gateway.confirmPayout(reference);
        } else if (reference && !kind.outgoing && gateway.confirm) {
          status = await gateway.confirm(reference);
        }

        let reason = status === 'pending' || status === 'succeeded' ? null : `provider: ${status}`;
        if (status === 'pending' && !kind.outgoing && age > GIVE_UP_AFTER_MS) {
          // A success that still arrives later replaces this.
          status = 'failed';
          reason = 'not approved within a day';
        }
        if (status === 'pending') {
          counts.still_open += 1;
          continue;
        }
        const [name, args] = kind.finish(row, status, reason);
        const { error: finishError } = await service.rpc(name, args);
        if (finishError) throw finishError;
        counts.finished += 1;
      } catch (error) {
        counts.errors += 1;
        logger.error('reconcile_failed', error, { kind: kind.name, id: row.id });
      }
    }
  }

  return success(counts);
}
