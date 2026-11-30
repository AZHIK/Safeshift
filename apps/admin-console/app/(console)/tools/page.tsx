import Link from 'next/link';

import { signOutAction } from '@/app/actions/auth';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { ToolsList } from '@/components/tools-list';
import { getAdminSession } from '@/lib/auth';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { TOOL_GROUPS, toolsFor, workLinksFor, type ToolGroupId } from '@/lib/navigation';

export const dynamic = 'force-dynamic';

const GROUP_IDS = new Set<string>(['work', ...TOOL_GROUPS.map((group) => group.id)]);

export default async function ToolsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const session = await getAdminSession();
  if (!session) return null;
  const params = await searchParams;
  const { permissions } = await getCallerPermissions();

  const requested = typeof params.group === 'string' ? params.group : '';
  const tools = toolsFor(permissions, session.role);
  const work = workLinksFor(permissions, session.role);

  return (
    <>
      <PageHeader
        title="All tools"
        description="Every page you can open. Search, or pick a group."
      />
      <Notice searchParams={params} />
      <ToolsList
        groups={TOOL_GROUPS}
        initialGroup={GROUP_IDS.has(requested) ? (requested as ToolGroupId) : null}
        tools={tools}
        work={work}
      />
      <section aria-labelledby="account-title" className="card card-pad tools-account">
        <h2 className="card-title" id="account-title">
          Your account
        </h2>
        <p className="card-sub">
          {session.name}
          {session.email ? ` · ${session.email}` : ''} · {session.role.replaceAll('_', ' ')}
        </p>
        <div className="inline" style={{ gap: 8, marginTop: 10 }}>
          <Link className="btn" href="/password">
            Change password
          </Link>
          <form action={signOutAction}>
            <button className="btn" type="submit">
              Sign out
            </button>
          </form>
        </div>
      </section>
    </>
  );
}
