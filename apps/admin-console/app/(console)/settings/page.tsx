import Link from 'next/link';
import { redirect } from 'next/navigation';

import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { requireArea } from '@/lib/guard';

export const dynamic = 'force-dynamic';

export default async function SettingsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const session = await requireArea('settings');
  const params = await searchParams;

  if (session.role === 'fleet_owner') {
    return (
      <>
        <PageHeader
          title="Settings"
          description="Fleet-owner access is limited to your own fleet. Contact SafeShift operations for changes to your account."
        />
        <Notice searchParams={params} />
        <div className="card card-pad">
          <h2 className="card-title">Your access</h2>
          <p className="card-sub">Signed in as {session.email ?? session.name}.</p>
          <div style={{ marginTop: 12 }}>
            <StatusBadge value="fleet_owner" />
          </div>
          <p className="small muted" style={{ marginTop: 14 }}>
            Role changes, billing configuration, and fleet ownership transfers are performed by
            SafeShift staff and recorded in the audit log.
          </p>
          <Link className="btn" href="/fleets">
            Open my fleet
          </Link>
        </div>
      </>
    );
  }

  // Staff settings live in All tools. The old address keeps bookmarks working.
  redirect('/tools?group=settings');
}
