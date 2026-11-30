import Link from 'next/link';
import { Suspense, type ReactNode } from 'react';

import { signOutAction } from '@/app/actions/auth';
import type { AdminSession } from '@/lib/auth';
import { homeFor, workLinksFor, type NavLink } from '@/lib/navigation';

import { MainNav } from './main-nav';

/**
 * The console frame: a short main menu (Home, up to two work links, All
 * tools) and the page. Every other destination is in All tools.
 */
export function Shell({
  session,
  permissions,
  children,
}: {
  session: AdminSession;
  permissions: string[];
  children: ReactNode;
}) {
  const held = new Set(permissions);
  const links: NavLink[] = [
    homeFor(session.role),
    ...workLinksFor(held, session.role),
    { href: '/tools', label: 'All tools' },
  ];

  return (
    <div className="shell">
      <aside className="sidebar">
        <Link className="brand" href={links[0].href}>
          <div className="brand-mark">S</div>
          <div>
            <div className="brand-name">SafeShift</div>
            <div className="brand-sub">Operations console</div>
          </div>
        </Link>
        <Suspense fallback={<nav className="main-nav" aria-label="Main menu" />}>
          <MainNav links={links} />
        </Suspense>
        <div className="sidebar-footer">
          <div className="sidebar-user">
            <div>{session.name}</div>
            <div>{session.email}</div>
          </div>
          <span className="sidebar-role">{session.role.replaceAll('_', ' ')}</span>
          <form action={signOutAction} style={{ marginTop: 10 }}>
            <button className="signout" type="submit">
              Sign out
            </button>
          </form>
        </div>
      </aside>
      <main className="main">{children}</main>
    </div>
  );
}
