import { describe, expect, it } from 'vitest';

import { homeFor, isCurrent, toolsFor, workLinksFor } from '@/lib/navigation';

const FULL = new Set([
  'view_incidents',
  'manage_incidents',
  'view_verifications',
  'verify_driver',
  'view_all_tickets',
  'manage_tickets',
  'view_all_users',
  'view_all_jobs',
  'assign_drivers',
  'view_all_drivers',
  'view_all_payments',
  'process_refunds',
  'view_payouts',
  'manage_vehicle_catalog',
  'manage_support',
  'view_analytics',
  'view_audit',
  'manage_records',
]);

describe('main menu', () => {
  it('puts safety work first for staff with several duties', () => {
    expect(workLinksFor(FULL, 'super_admin').map((link) => link.label)).toEqual([
      'Safety alerts',
      'Document checks',
    ]);
  });

  it('never offers a ticket-only account a page that sends it back to Home', () => {
    const ticketsOnly = new Set(['view_all_tickets']);
    const links = workLinksFor(ticketsOnly, 'support_agent');
    expect(links).toEqual([{ href: '/support', label: 'Tickets' }]);
    const tools = toolsFor(ticketsOnly, 'support_agent').map((tool) => tool.href);
    expect(tools).toEqual(['/support']);
    expect(tools).not.toContain('/incidents');
    expect(tools).not.toContain('/verifications');
  });

  it('gives a fleet owner their own fleet as Home, its sections, and no staff tools', () => {
    expect(homeFor('fleet_owner')).toEqual({ href: '/fleet', label: 'My fleet' });
    expect(workLinksFor(new Set(), 'fleet_owner').map((link) => link.href)).toEqual([
      '/fleet/drivers',
      '/fleet/vehicles',
      '/fleet/jobs',
      '/fleet/earnings',
    ]);
    expect(toolsFor(new Set(), 'fleet_owner').map((tool) => tool.href)).toEqual([
      '/fleet',
      '/fleet/drivers',
      '/fleet/vehicles',
      '/fleet/jobs',
      '/fleet/earnings',
      '/fleet/wallet',
      '/fleet/settings',
      '/settings',
    ]);
    // Home is not also highlighted on the fleet's other sections.
    expect(isCurrent('/fleet', '/fleet/drivers')).toBe(false);
    expect(isCurrent('/fleet/drivers', '/fleet/drivers/abc')).toBe(true);
  });

  it('marks only the page being shown', () => {
    expect(isCurrent('/dashboard', '/dashboard')).toBe(true);
    expect(isCurrent('/support', '/support/123')).toBe(true);
    expect(isCurrent('/support', '/supporters')).toBe(false);
    expect(isCurrent('/tools?group=settings', '/tools', 'group=settings')).toBe(true);
    expect(isCurrent('/tools?group=settings', '/tools', '')).toBe(false);
  });
});

describe('All tools', () => {
  const tools = toolsFor(FULL, 'super_admin');

  it('lists dedicated editors for support categories and vehicle types', () => {
    const find = (words: string) =>
      tools.filter((tool) => `${tool.label} ${tool.keywords ?? ''}`.toLowerCase().includes(words));
    expect(find('support categories').map((tool) => tool.href)).toEqual([
      '/settings/configuration/support-categories',
    ]);
    expect(
      tools.filter((tool) => tool.label.toLowerCase() === 'vehicle types').map((tool) => tool.href),
    ).toEqual(['/settings/configuration/vehicle-types']);
    expect(tools.map((tool) => tool.href)).toContain('/catalog');
  });

  it('keeps groups in order and puts general data edits under Settings', () => {
    const order = ['jobs', 'safety', 'money', 'reports', 'settings'];
    const seen = tools.map((tool) => order.indexOf(tool.group));
    expect(seen).toEqual([...seen].sort((a, b) => a - b));
    expect(tools.find((tool) => tool.href === '/data')?.group).toBe('settings');
    expect(tools.find((tool) => tool.href === '/audit')?.label).toBe('Change history');
  });

  it('only lists setup pages the person holds the permission for', () => {
    const hrefs = toolsFor(new Set(['manage_support']), 'support_lead').map((tool) => tool.href);
    expect(hrefs).toContain('/settings/configuration/support-categories');
    expect(hrefs).not.toContain('/settings/configuration/countries');
  });
});

describe('Staff accounts', () => {
  it('is listed only for people who can manage staff', () => {
    const hrefs = (held: string[]) =>
      toolsFor(new Set(held), 'operations_admin').map((tool) => tool.href);
    expect(hrefs(['manage_admins'])).toContain('/staff');
    expect(hrefs(['view_all_users'])).not.toContain('/staff');
  });
});
