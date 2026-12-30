import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

import { setPaymentProviderAction } from '../actions';

export const dynamic = 'force-dynamic';

type Provider = {
  id: string;
  code: string;
  name: string;
  is_active: boolean;
  is_default: boolean;
  supports_payouts: boolean;
  countries: { name?: string } | null;
};

/** Credentials each gateway reads from Supabase secrets / Vault. */
const SECRETS: Record<string, string> = {
  snippe: 'SNIPPE_API_KEY, SNIPPE_WEBHOOK_SECRET',
};

function ChangeButton({
  id,
  change,
  label,
  primary,
}: {
  id: string;
  change: string;
  label: string;
  primary?: boolean;
}) {
  return (
    <form action={setPaymentProviderAction} className="inline">
      <input name="provider_id" type="hidden" value={id} />
      <input name="change" type="hidden" value={change} />
      <button className={`btn btn-sm${primary ? ' btn-primary' : ''}`} type="submit">
        {label}
      </button>
    </form>
  );
}

/** Which gateway collects payments and top-ups in each country. */
export default async function PaymentProvidersPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('payments');
  const params = await searchParams;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from('payment_providers')
    .select('id, code, name, is_active, is_default, supports_payouts, countries(name)')
    .eq('code', 'snippe')
    .order('code');
  const providers = (data ?? []) as unknown as Provider[];

  return (
    <>
      <PageHeader
        title="Payment providers"
        description="Snippe collects customer payments and wallet top-ups and sends payouts in each country where it is on. Refunds are sent by hand."
        actions={
          <Link className="btn" href="/payments">
            Back to payments
          </Link>
        }
      />
      <Notice searchParams={params} />
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      <DataTable
        columns={['Provider', 'Country', 'Status', 'Payouts', 'Credentials']}
        empty="No payment providers configured."
        rows={providers.map((p) => [
          <span key="n">
            <strong>{p.name}</strong>{' '}
            {p.is_default ? <StatusBadge label="Default" value="active" /> : null}
          </span>,
          p.countries?.name ?? '—',
          <StatusBadge
            key="s"
            label={p.is_active ? 'On' : 'Off'}
            value={p.is_active ? 'active' : 'inactive'}
          />,
          p.supports_payouts ? 'Yes' : 'No',
          <code key="c" style={{ fontSize: 11 }}>
            {SECRETS[p.code] ?? '—'}
          </code>,
        ])}
        actions={providers.map((p) => (
          <div className="inline" key={p.id} style={{ gap: 6 }}>
            {!p.is_default ? (
              <ChangeButton change="default" id={p.id} label="Make default" primary />
            ) : null}
            {p.is_active && !p.is_default ? (
              <ChangeButton change="deactivate" id={p.id} label="Turn off" />
            ) : null}
            {!p.is_active ? <ChangeButton change="activate" id={p.id} label="Turn on" /> : null}
          </div>
        ))}
      />
      <p className="muted" style={{ marginTop: 12 }}>
        Webhook address to enter in Snippe:{' '}
        <code>https://&lt;project&gt;.supabase.co/functions/v1/payment-webhook/snippe</code>
      </p>
    </>
  );
}
