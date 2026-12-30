import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { ListLimitNote } from '@/components/list-limit-note';
import { PageHeader } from '@/components/page-header';
import { accountItems, RecordActions } from '@/components/record-actions';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { formatDate, formatMoney, shortId } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { loadProfileSummaries } from '@/lib/profile-summaries';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

const LIMIT = 100;

/** Customer-app accounts only (a row in public.customers), not all profiles. */
export default async function CustomersPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string }>;
}) {
  await requireArea('customers');
  const { q: rawQuery } = await searchParams;
  const query = (rawQuery ?? '').trim();
  const supabase = await createClient();

  // Profile search gives us a privacy-audited name, phone, and email lookup;
  // restricting the customer query by those IDs keeps this list customer-only.
  const search = query
    ? await supabase.rpc('admin_search_profiles', { p_query: query, p_limit: LIMIT })
    : null;
  const matchedIds = (search?.data ?? []).map(
    (profile: { profile_id: string }) => profile.profile_id,
  );
  const customerResult =
    query && matchedIds.length === 0
      ? { data: [], error: search?.error ?? null }
      : await (query
          ? supabase
              .from('customers')
              .select('id, is_flagged, flagged_reason, rating, total_jobs, total_spent, created_at')
              .in('id', matchedIds)
              .order('created_at', { ascending: false })
          : supabase
              .from('customers')
              .select('id, is_flagged, flagged_reason, rating, total_jobs, total_spent, created_at')
              .order('created_at', { ascending: false })
              .limit(LIMIT));
  const customers = customerResult.data ?? [];
  const people = await loadProfileSummaries(
    supabase,
    customers.map((customer) => customer.id),
  );
  const error = search?.error ?? customerResult.error;

  return (
    <>
      <PageHeader
        records={['customers']}
        title="Customers"
        description="Accounts created in the SafeShift customer app, with their account standing and marketplace activity."
      />
      <form className="card card-pad form-row" method="get" style={{ marginBottom: 12 }}>
        <div className="field" style={{ flex: 1 }}>
          <label htmlFor="q">Search customer name, phone, or email</label>
          <input
            className="input"
            defaultValue={query}
            id="q"
            name="q"
            placeholder="e.g. Asha or +255…"
          />
        </div>
        <button className="btn btn-primary" type="submit">
          Search
        </button>
        {query ? (
          <Link className="btn" href="/customers">
            Clear
          </Link>
        ) : null}
      </form>
      {error ? <div className="notice notice-error">{friendlyError(error.message)}</div> : null}
      {!query ? (
        <ListLimitNote
          count={customers.length}
          limit={LIMIT}
          noun="customers"
          records="customers"
        />
      ) : null}
      <div className="card">
        <DataTable
          columns={[
            'Customer',
            'Account',
            'Customer status',
            'Rating',
            'Jobs',
            'Total spent',
            'Joined',
          ]}
          rows={customers.map((customer) => {
            const person = people.get(customer.id);
            return [
              <div key="customer">
                <Link href={`/users/${customer.id}`}>
                  <strong>
                    {person?.full_name ??
                      person?.display_name ??
                      `Customer ${shortId(customer.id)}`}
                  </strong>
                </Link>
                <div className="small muted">{person?.phone ?? person?.email ?? '—'}</div>
              </div>,
              <StatusBadge
                key="account"
                value={person?.is_active === false ? 'disabled' : 'active'}
              />,
              customer.is_flagged ? (
                <span key="customer-status" title={customer.flagged_reason ?? undefined}>
                  <StatusBadge value="flagged" />
                </span>
              ) : (
                <StatusBadge key="customer-status" value="clear" />
              ),
              <span key="rating">
                {customer.rating == null ? '—' : Number(customer.rating).toFixed(1)}
              </span>,
              <span key="jobs">{customer.total_jobs ?? 0}</span>,
              <span className="small" key="spent">
                {formatMoney(customer.total_spent)}
              </span>,
              <span className="small muted" key="joined">
                {formatDate(customer.created_at)}
              </span>,
            ];
          })}
          actions={customers.map((customer) => {
            const person = people.get(customer.id);
            return (
              <RecordActions
                id={customer.id}
                items={accountItems({
                  profileId: customer.id,
                  isActive: person?.is_active !== false,
                })}
                key={customer.id}
                label={`Actions for ${person?.full_name ?? person?.display_name ?? 'customer'}`}
                table="profiles"
                viewHref={`/users/${customer.id}`}
              />
            );
          })}
          empty={query ? 'No customer accounts match that search.' : 'No customer accounts found.'}
        />
      </div>
    </>
  );
}
