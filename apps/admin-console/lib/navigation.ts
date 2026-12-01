/**
 * The console's navigation: the short main menu and the All tools list.
 *
 * The main menu is Home, up to two work links chosen for the person's team,
 * and All tools. Everything else lives in the All tools list, grouped by
 * purpose. Every entry is filtered by the same permission rules the pages use
 * (`canSee` and the configuration permissions), so nobody is shown a link
 * that sends them back to Home.
 */

import { canSee } from './areas';
import { CONFIGURATION_GROUPS } from './configuration/resources';

export type ToolGroupId = 'work' | 'jobs' | 'safety' | 'money' | 'reports' | 'settings';

export type Tool = {
  href: string;
  label: string;
  group: Exclude<ToolGroupId, 'work'>;
  /** Extra words people may search for. */
  keywords?: string;
};

export const TOOL_GROUPS: { id: Exclude<ToolGroupId, 'work'>; label: string }[] = [
  { id: 'jobs', label: 'Jobs and people' },
  { id: 'safety', label: 'Safety and support' },
  { id: 'money', label: 'Money' },
  { id: 'reports', label: 'Reports' },
  { id: 'settings', label: 'Settings' },
];

type AreaTool = Tool & { area: string };

/** Console pages, each guarded by the area its page checks with requireArea. */
const AREA_TOOLS: AreaTool[] = [
  { href: '/jobs', label: 'Jobs', group: 'jobs', area: 'jobs', keywords: 'moves trips bookings' },
  {
    href: '/jobs/stuck',
    label: 'Jobs that need help',
    group: 'jobs',
    area: 'jobs',
    keywords: 'stuck dispatch search driver',
  },
  {
    href: '/users',
    label: 'People',
    group: 'jobs',
    area: 'users',
    keywords: 'users customers accounts',
  },
  { href: '/drivers', label: 'Drivers', group: 'jobs', area: 'drivers' },
  { href: '/vehicles', label: 'Vehicles', group: 'jobs', area: 'vehicles', keywords: 'trucks registration plates fleet' },
  { href: '/fleets', label: 'Fleets', group: 'jobs', area: 'fleets', keywords: 'fleet owners' },

  {
    href: '/incidents',
    label: 'Safety alerts',
    group: 'safety',
    area: 'incidents',
    keywords: 'sos emergency incidents',
  },
  {
    href: '/verifications',
    label: 'Document checks',
    group: 'safety',
    area: 'verifications',
    keywords: 'verification queue review documents',
  },
  { href: '/registry', label: 'Registry checks', group: 'safety', area: 'registry' },
  { href: '/disputes', label: 'Disputes', group: 'safety', area: 'disputes' },
  {
    href: '/support',
    label: 'Tickets',
    group: 'safety',
    area: 'support',
    keywords: 'support customer conversations',
  },
  {
    href: '/announcements',
    label: 'Announcements',
    group: 'safety',
    area: 'announcements',
    keywords: 'notifications broadcast',
  },

  {
    href: '/payments',
    label: 'Payments',
    group: 'money',
    area: 'payments',
    keywords: 'charges refunds',
  },
  {
    href: '/payouts',
    label: 'Payouts',
    group: 'money',
    area: 'payouts',
    keywords: 'driver payouts batches',
  },
  { href: '/invoices', label: 'Business invoices', group: 'money', area: 'invoices' },
  { href: '/pricing', label: 'Pricing and tariffs', group: 'money', area: 'pricing' },
  {
    href: '/promos',
    label: 'Promotions',
    group: 'money',
    area: 'promos',
    keywords: 'promo codes discounts',
  },

  {
    href: '/analytics',
    label: 'Reports',
    group: 'reports',
    area: 'analytics',
    keywords: 'analytics weekly totals booking value',
  },
  {
    href: '/audit',
    label: 'Change history',
    group: 'reports',
    area: 'audit',
    keywords: 'audit log staff activity',
  },
  { href: '/governance', label: 'Regulatory reporting', group: 'reports', area: 'governance' },
  {
    href: '/records/consent',
    label: 'Consent records',
    group: 'reports',
    area: 'consent',
    keywords: 'consent ledger',
  },
  {
    href: '/data-requests',
    label: 'Data requests',
    group: 'reports',
    area: 'data-requests',
    keywords: 'privacy export erase',
  },

  {
    href: '/catalog',
    label: 'Vehicle types',
    group: 'settings',
    area: 'catalog',
    keywords: 'vehicle categories catalogue',
  },
  {
    href: '/catalog#cargo-types',
    label: 'Cargo types',
    group: 'settings',
    area: 'catalog',
    keywords: 'cargo catalogue',
  },
  {
    href: '/data',
    label: 'Data records',
    group: 'settings',
    area: 'data',
    keywords: 'all data edit delete tables',
  },
  {
    href: '/staff',
    label: 'Staff accounts',
    group: 'settings',
    area: 'staff',
    keywords: 'add user staff member team admin role invite people',
  },
];

/**
 * Setup pages already reachable through another tool. They keep working at
 * their address but are not listed twice, so a search leads to one editor.
 */
const COVERED_CONFIGURATION = new Set([
  '/settings/configuration/vehicle-types',
  '/settings/configuration/cargo-types',
]);

/** The setup pages this person may open, flattened into the Settings group. */
function configurationTools(permissions: ReadonlySet<string>): Tool[] {
  const tools: Tool[] = [];
  for (const group of CONFIGURATION_GROUPS) {
    for (const item of group.items) {
      const entries = item.children?.length ? item.children : [item];
      for (const entry of entries) {
        if (!permissions.has(entry.permission) || COVERED_CONFIGURATION.has(entry.href)) continue;
        tools.push({
          href: entry.href,
          label: entry.label,
          group: 'settings',
          keywords: group.label,
        });
      }
    }
  }
  return tools;
}

/** Every tool this person may open, in group order. */
export function toolsFor(permissions: ReadonlySet<string>, role: string): Tool[] {
  if (role === 'fleet_owner') {
    return [
      { href: '/fleet', label: 'My fleet', group: 'jobs', keywords: 'overview home' },
      { href: '/fleet/drivers', label: 'Drivers', group: 'jobs', keywords: 'add driver documents licence' },
      { href: '/fleet/vehicles', label: 'Vehicles', group: 'jobs', keywords: 'add vehicle truck assign documents' },
      { href: '/fleet/jobs', label: 'Jobs', group: 'jobs', keywords: 'trips live location' },
      { href: '/fleet/earnings', label: 'Earnings', group: 'jobs', keywords: 'payouts statement money' },
      { href: '/fleet/settings', label: 'Fleet details', group: 'settings', keywords: 'payout account contacts tin' },
      { href: '/settings', label: 'Your access', group: 'settings', keywords: 'account role' },
    ];
  }
  const fromAreas: Tool[] = AREA_TOOLS.filter((tool) => canSee(permissions, tool.area, role)).map(
    (tool) => ({ href: tool.href, label: tool.label, group: tool.group, keywords: tool.keywords }),
  );
  const all = [...fromAreas, ...configurationTools(permissions)];
  const order = TOOL_GROUPS.map((group) => group.id);
  return all.sort((a, b) => order.indexOf(a.group) - order.indexOf(b.group));
}

export type NavLink = { href: string; label: string };

/**
 * The two work links for each team, in priority order. Someone with several
 * duties gets the first team that matches, so safety staff always see
 * urgent alerts first.
 */
const TEAMS: { id: string; areas: [string, string]; links: [NavLink, NavLink] }[] = [
  {
    id: 'safety',
    areas: ['incidents', 'verifications'],
    links: [
      { href: '/incidents', label: 'Safety alerts' },
      { href: '/verifications', label: 'Document checks' },
    ],
  },
  {
    id: 'support',
    areas: ['support', 'users'],
    links: [
      { href: '/support', label: 'Tickets' },
      { href: '/users', label: 'People' },
    ],
  },
  {
    id: 'dispatch',
    areas: ['jobs', 'drivers'],
    links: [
      { href: '/jobs', label: 'Jobs' },
      { href: '/drivers', label: 'Drivers' },
    ],
  },
  {
    id: 'finance',
    areas: ['payments', 'payouts'],
    links: [
      { href: '/payments', label: 'Payments' },
      { href: '/payouts', label: 'Payouts' },
    ],
  },
  {
    id: 'catalog',
    areas: ['catalog', 'settings'],
    links: [
      { href: '/catalog', label: 'Vehicle types' },
      { href: '/tools?group=settings', label: 'Settings' },
    ],
  },
];

/** A team matches when the person can open its first work link. */
export function workLinksFor(permissions: ReadonlySet<string>, role: string): NavLink[] {
  if (role === 'fleet_owner') {
    return [
      { href: '/fleet/drivers', label: 'Drivers' },
      { href: '/fleet/vehicles', label: 'Vehicles' },
      { href: '/fleet/jobs', label: 'Jobs' },
      { href: '/fleet/earnings', label: 'Earnings' },
    ];
  }
  for (const team of TEAMS) {
    if (!canSee(permissions, team.areas[0], role)) continue;
    return team.links.filter((_, index) => canSee(permissions, team.areas[index], role));
  }
  return [];
}

/** Home is the person's own fleet for a fleet owner, the dashboard for staff. */
export function homeFor(role: string): NavLink {
  return role === 'fleet_owner'
    ? { href: '/fleet', label: 'My fleet' }
    : { href: '/dashboard', label: 'Home' };
}

/** Whether a menu link is the page being shown. */
export function isCurrent(href: string, pathname: string, search = ''): boolean {
  const [path, query] = href.split('?');
  if (query) return pathname === path && search.includes(query);
  if (path === '/dashboard' || path === '/fleet') return pathname === path;
  return pathname === path || pathname.startsWith(`${path}/`);
}
