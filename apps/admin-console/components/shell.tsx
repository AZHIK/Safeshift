import Link from 'next/link';
import { redirect } from 'next/navigation';
import { Suspense, type ReactNode } from 'react';

import ConsoleLoading from '@/app/(console)/loading';
import { signOutAction } from '@/app/actions/auth';
import { getAdminSession } from '@/lib/auth';
import { getCallerPermissions } from '@/lib/configuration/guard';
import { homeFor, TOOL_GROUPS, toolsFor, workLinksFor, type NavLink } from '@/lib/navigation';

import { MainNav } from './main-nav';
import { TopNavigation } from './top-navigation';

/**
 * The console frame: a short main menu, then expandable, permission-aware
 * tool categories and the page. Every tool remains reachable from the frame.
 *
 * The frame renders at once, without waiting for Supabase. The menu, the
 * signed-in person and the page stream in when the session and permissions
 * have loaded; until then each shows a skeleton.
 */
export function Shell({ children }: { children: ReactNode }) {
  return (
    <div className="shell">
      <aside className="sidebar">
        {/* /dashboard sends a fleet owner on to their fleet. */}
        <Link className="brand" href="/dashboard">
          <div className="brand-mark">S</div>
          <div>
            <div className="brand-name">SafeShift</div>
            <div className="brand-sub">Operations console</div>
          </div>
        </Link>
        <Suspense fallback={<NavSkeleton />}>
          <SessionNav />
        </Suspense>
        <div className="sidebar-footer">
          <Suspense fallback={<UserSkeleton />}>
            <SessionUser />
          </Suspense>
          <form action={signOutAction} style={{ marginTop: 10 }}>
            <button className="signout" type="submit">
              Sign out
            </button>
          </form>
        </div>
      </aside>
      <main className="main">
        <Suspense fallback={<ConsoleLoading />}>
          <SessionGate>{children}</SessionGate>
        </Suspense>
      </main>
    </div>
  );
}

/**
 * Shows the page only to an active admin or fleet owner. The session and
 * permission lookups are cached per request, so the menu, the user card and
 * the page share one set of calls.
 */
async function SessionGate({ children }: { children: ReactNode }) {
  const session = await getAdminSession();
  if (!session) {
    redirect('/login?error=Your account has no active admin or fleet-owner role.');
  }
  return (
    <>
      <TopNavigation session={session} />
      {children}
    </>
  );
}

async function SessionNav() {
  const [session, caller] = await Promise.all([getAdminSession(), getCallerPermissions()]);
  if (!session) return <nav className="main-nav" aria-label="Main menu" />;
  const tools = toolsFor(caller.permissions, session.role);
  const links: NavLink[] = [
    // The executive dashboard deliberately has a super-admin-only gate. Other
    // staff start from their work links instead of being offered a dead-end.
    ...(session.role === 'fleet_owner' || caller.isSuperAdmin ? [homeFor(session.role)] : []),
    ...workLinksFor(caller.permissions, session.role),
  ];
  // MainNav reads the URL's search params, which needs its own boundary.
  return (
    <>
      <Suspense fallback={<nav className="main-nav" aria-label="Main menu" />}>
        <MainNav links={links} />
      </Suspense>
      <nav className="sidebar-tool-nav" aria-label="Browse tool categories">
        <span className="sidebar-tool-nav-label">Browse tools</span>
        {TOOL_GROUPS.map((group) => {
          const groupTools = tools.filter((tool) => tool.group === group.id);
          if (groupTools.length === 0) return null;
          return (
            <details className="sidebar-tool-group" key={group.id}>
              <summary>{group.label}</summary>
              <div className="sidebar-tool-links">
                {groupTools.map((tool) => (
                  <Link href={tool.href} key={tool.href}>
                    {tool.label}
                  </Link>
                ))}
              </div>
            </details>
          );
        })}
      </nav>
    </>
  );
}

async function SessionUser() {
  const session = await getAdminSession();
  if (!session) return null;
  return (
    <>
      <div className="sidebar-user">
        <div>{session.name}</div>
        <div>{session.email}</div>
      </div>
      <span className="sidebar-role">{session.role.replaceAll('_', ' ')}</span>
    </>
  );
}

function NavSkeleton() {
  return (
    <nav className="main-nav" aria-label="Main menu" aria-busy="true">
      {[70, 55, 60].map((width) => (
        <span
          className="skeleton"
          key={width}
          style={{ width: `${width}%`, margin: '10px 12px' }}
        />
      ))}
    </nav>
  );
}

function UserSkeleton() {
  return (
    <div className="sidebar-user" aria-hidden="true">
      <span className="skeleton" style={{ width: '60%' }} />
      <span className="skeleton" style={{ width: '80%', marginTop: 6 }} />
    </div>
  );
}
