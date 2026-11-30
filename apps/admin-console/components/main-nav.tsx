'use client';

import Link from 'next/link';
import { usePathname, useSearchParams } from 'next/navigation';

import { isCurrent, type NavLink } from '@/lib/navigation';

/**
 * Home, the person's work links and All tools, always in the same order.
 * The link for the page being shown is marked with aria-current.
 */
export function MainNav({ links }: { links: NavLink[] }) {
  const pathname = usePathname() ?? '';
  const search = useSearchParams()?.toString() ?? '';

  // Only one link is marked: the most specific match wins.
  const current = links
    .filter((link) => isCurrent(link.href, pathname, search))
    .sort((a, b) => b.href.length - a.href.length)[0]?.href;

  return (
    <nav className="main-nav" aria-label="Main menu">
      {links.map((link) => (
        <Link
          aria-current={link.href === current ? 'page' : undefined}
          className="nav-link"
          href={link.href}
          key={link.href}
        >
          {link.label}
        </Link>
      ))}
    </nav>
  );
}
