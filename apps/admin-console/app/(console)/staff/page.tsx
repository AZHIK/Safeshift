import Link from 'next/link';

import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { RecordActions } from '@/components/record-actions';
import { StatusBadge } from '@/components/status-badge';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { formatDate } from '@/lib/format';
import { friendlyError } from '@/lib/errors';
import { requireArea } from '@/lib/guard';
import { attachProfiles } from '@/lib/profile-summaries';
import { loadEntityNames } from '@/lib/record-labels';
import { createClient } from '@/lib/supabase/server';

import { AddStaffDialog } from './add-staff-dialog';

export const dynamic = 'force-dynamic';

type Grant = {
  id: string;
  profile_id: string;
  role_name: string;
  is_active: boolean;
  granted_at: string;
  expires_at: string | null;
  revoked_at: string | null;
  profiles: {
    full_name: string | null;
    display_name: string | null;
    email: string | null;
    phone: string | null;
  } | null;
  countries: { name: string | null } | null;
  cities: { name: string | null } | null;
};

/** A role grant whose end date has passed. */
function hasEnded(expiresAt: string | null): boolean {
  return expiresAt !== null && Date.parse(expiresAt) <= Date.now();
}

/**
 * Staff accounts: everyone who can sign in to the console, with their role,
 * and the place to add a new staff member.
 */
export default async function StaffPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('staff');
  const params = await searchParams;
  const supabase = await createClient();
  const caller = await getCallerPermissions();

  const [grants, roles, countries, cities] = await Promise.all([
    supabase
      .from('admin_roles')
      .select(
        'id, profile_id, role_name, is_active, granted_at, expires_at, revoked_at, countries(name), cities(name)',
      )
      .is('revoked_at', null)
      .order('granted_at', { ascending: false })
      .limit(500),
    supabase.from('admin_role_definitions').select('role_name, label').order('label'),
    supabase.from('countries').select('id, name').eq('is_active', true).order('name'),
    supabase.from('cities').select('id, name, country_id').eq('is_active', true).order('name'),
  ]);

  const labels = new Map(
    ((roles.data ?? []) as { role_name: string; label: string }[]).map((role) => [
      role.role_name,
      role.label,
    ]),
  );
  // Only a super admin can add another super admin; the server checks this too.
  const roleChoices = [...labels.entries()]
    .filter(([name]) => name !== 'super_admin' || caller.isSuperAdmin)
    .map(([value, label]) => ({ value, label }));
  const rows = (grants.data ?? []) as unknown as Grant[];
  // People are read through the logged profile function: embedding profiles
  // in the query above would fail (their access log cannot be written in a
  // read-only query). Staff managers without access to people's details
  // still get names from the console-wide name lookup.
  await attachProfiles(supabase, rows as unknown as Record<string, unknown>[]);
  const missing = rows.filter((row) => !row.profiles).map((row) => row.profile_id);
  if (missing.length) {
    const names = await loadEntityNames({ profiles: missing });
    for (const row of rows) {
      const name = row.profiles ? null : names.profiles?.[row.profile_id];
      if (name) row.profiles = { full_name: name, display_name: null, email: null, phone: null };
    }
  }

  return (
    <>
      <PageHeader
        title="Staff accounts"
        description="Everyone who can sign in to this console and the role they hold. Add a staff member to create their account and give them a role in one step."
        actions={
          <>
            <AddStaffDialog
              cities={(cities.data ?? []).map((c) => ({
                id: c.id,
                name: c.name,
                country_id: c.country_id,
              }))}
              countries={(countries.data ?? []).map((c) => ({ id: c.id, name: c.name }))}
              roles={roleChoices}
            />
            <Link className="btn" href="/settings/configuration/admin-roles">
              Give an existing person a role
            </Link>
          </>
        }
      />
      <Notice searchParams={params} />
      <div className="card">
        {grants.error ? (
          <div className="notice notice-error" role="alert" style={{ margin: 16 }}>
            We could not load the staff list ({friendlyError(grants.error.message)}).{' '}
            <Link className="btn btn-sm" href="/staff">
              Try again
            </Link>
          </div>
        ) : (
          <DataTable
            columns={['Person', 'Role', 'Where', 'Since', 'Access ends', 'Status']}
            rows={rows.map((grant) => {
              const person = grant.profiles;
              const expired = hasEnded(grant.expires_at);
              return [
                <div key="p">
                  <Link href={`/users/${grant.profile_id}`}>
                    <strong>
                      {person?.full_name ??
                        person?.display_name ??
                        person?.email ??
                        'Unnamed person'}
                    </strong>
                  </Link>
                  <div className="small muted">{person?.email ?? person?.phone ?? ''}</div>
                </div>,
                labels.get(grant.role_name) ?? grant.role_name,
                <span className="small" key="w">
                  {grant.cities?.name
                    ? `${grant.cities.name}, ${grant.countries?.name ?? ''}`
                    : (grant.countries?.name ?? 'All countries')}
                </span>,
                <span className="small muted" key="s">
                  {formatDate(grant.granted_at)}
                </span>,
                <span className="small muted" key="e">
                  {grant.expires_at ? formatDate(grant.expires_at) : 'No end date'}
                </span>,
                <StatusBadge
                  key="b"
                  label={expired ? 'Ended' : grant.is_active ? 'Active' : 'Paused'}
                  value={expired || !grant.is_active ? 'disabled' : 'active'}
                />,
              ];
            })}
            actions={rows.map((grant) => (
              <RecordActions
                generic="view"
                id={grant.id}
                items={[
                  { kind: 'link', label: 'Open person', href: `/users/${grant.profile_id}` },
                  {
                    kind: 'link',
                    label: 'Change or end this role',
                    href: '/settings/configuration/admin-roles',
                  },
                ]}
                key={grant.id}
                label="Actions for this staff member"
                table="admin_roles"
              />
            ))}
            empty="No staff accounts yet. Use Add staff member."
          />
        )}
      </div>
    </>
  );
}
