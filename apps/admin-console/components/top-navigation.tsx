'use client';

import Link from 'next/link';
import { useEffect, useRef } from 'react';

import { signOutAction } from '@/app/actions/auth';
import type { AdminSession } from '@/lib/auth';

type IconName = 'bell' | 'sun' | 'language' | 'user' | 'chevron';

function Icon({ name }: { name: IconName }) {
  const paths: Record<IconName, React.ReactNode> = {
    bell: <path d="M18 9a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4" />,
    sun: (
      <>
        <circle cx="12" cy="12" r="4" />
        <path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41" />
      </>
    ),
    language: (
      <>
        <path d="M4 5h9M8.5 3v2c0 5-2.5 8-5 9M5 10c1.5 2 4 3.5 7 4M14 19l4-9 4 9M15.5 16h5" />
      </>
    ),
    user: (
      <>
        <circle cx="12" cy="8" r="4" />
        <path d="M4 21c.7-4 3.3-6 8-6s7.3 2 8 6" />
      </>
    ),
    chevron: <path d="m8 10 4 4 4-4" />,
  };
  return (
    <svg aria-hidden="true" className="top-nav-icon" fill="none" viewBox="0 0 24 24">
      {paths[name]}
    </svg>
  );
}

/** Compact global controls. Theme and language are intentionally informational until enabled. */
export function TopNavigation({ session }: { session: AdminSession }) {
  const navigationRef = useRef<HTMLElement>(null);
  const initial = session.name.trim().charAt(0).toUpperCase() || 'A';

  useEffect(() => {
    const closeMenus = () => {
      navigationRef.current
        ?.querySelectorAll<HTMLDetailsElement>('.top-nav-menu[open]')
        .forEach((menu) => menu.removeAttribute('open'));
    };
    const closeWhenOutside = (event: PointerEvent) => {
      if (event.target instanceof Node && navigationRef.current?.contains(event.target)) return;
      closeMenus();
    };
    const closeWithEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') closeMenus();
    };

    document.addEventListener('pointerdown', closeWhenOutside);
    document.addEventListener('keydown', closeWithEscape);
    return () => {
      document.removeEventListener('pointerdown', closeWhenOutside);
      document.removeEventListener('keydown', closeWithEscape);
    };
  }, []);

  const closeOtherMenus = (active: HTMLDetailsElement) => {
    if (!active.open) return;
    navigationRef.current
      ?.querySelectorAll<HTMLDetailsElement>('.top-nav-menu[open]')
      .forEach((menu) => {
        if (menu !== active) menu.removeAttribute('open');
      });
  };

  return (
    <header className="top-navigation" aria-label="Console controls" ref={navigationRef}>
      <div className="top-navigation-spacer" />
      <div className="top-navigation-actions">
        <details
          className="top-nav-menu"
          onToggle={(event) => closeOtherMenus(event.currentTarget)}
        >
          <summary aria-label="Notifications" className="top-icon-button">
            <Icon name="bell" />
            <span className="top-nav-indicator" aria-label="No unread notifications" />
          </summary>
          <div className="top-nav-popover top-nav-notifications">
            <strong>Notifications</strong>
            <p>You’re all caught up. New operational alerts will appear here.</p>
            <span className="top-nav-coming">Notification centre coming soon</span>
          </div>
        </details>

        <details
          className="top-nav-menu"
          onToggle={(event) => closeOtherMenus(event.currentTarget)}
        >
          <summary aria-label="Theme" className="top-icon-button">
            <Icon name="sun" />
          </summary>
          <div className="top-nav-popover">
            <strong>Appearance</strong>
            <p>Light mode is active. Theme selection will be available soon.</p>
            <button className="top-nav-disabled" disabled type="button">
              System default <span>Coming soon</span>
            </button>
          </div>
        </details>

        <details
          className="top-nav-menu"
          onToggle={(event) => closeOtherMenus(event.currentTarget)}
        >
          <summary aria-label="Language" className="top-icon-button">
            <Icon name="language" />
          </summary>
          <div className="top-nav-popover">
            <strong>Language</strong>
            <p>English is currently used throughout the console.</p>
            <button className="top-nav-disabled" disabled type="button">
              English <span>Translations coming soon</span>
            </button>
          </div>
        </details>

        <details
          className="top-nav-menu top-nav-account"
          onToggle={(event) => closeOtherMenus(event.currentTarget)}
        >
          <summary className="top-account-button">
            <span className="top-account-avatar">{initial}</span>
            <span className="top-account-name">{session.name}</span>
            <Icon name="chevron" />
          </summary>
          <div className="top-nav-popover top-account-popover">
            <div className="top-account-summary">
              <strong>{session.name}</strong>
              <span>{session.email ?? session.role.replaceAll('_', ' ')}</span>
            </div>
            <div className="top-account-links">
              <Link href="/settings">Profile &amp; preferences</Link>
              <Link href="/password">Password &amp; security</Link>
              <Link href="/tools?group=settings">Console settings</Link>
            </div>
            <form action={signOutAction}>
              <button className="top-account-signout" type="submit">
                Sign out
              </button>
            </form>
          </div>
        </details>
      </div>
    </header>
  );
}
