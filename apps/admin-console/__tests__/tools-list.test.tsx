import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';

const push = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ push }) }));

import { ToolsList } from '@/components/tools-list';
import { TOOL_GROUPS, toolsFor, workLinksFor } from '@/lib/navigation';

const held = new Set([
  'view_incidents',
  'view_verifications',
  'view_all_tickets',
  'manage_support',
]);

function renderList(initialGroup: 'settings' | null = null) {
  return render(
    <ToolsList
      groups={TOOL_GROUPS}
      initialGroup={initialGroup}
      tools={toolsFor(held, 'support_lead')}
      work={workLinksFor(held, 'support_lead')}
    />,
  );
}

describe('All tools', () => {
  it('lists the person’s work first', () => {
    renderList();
    const headings = screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent);
    expect(headings[0]).toBe('Your work');
  });

  it('opens with Settings selected from the old Settings address', () => {
    renderList('settings');
    expect(screen.getByRole('button', { name: 'Settings' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual([
      'Settings',
    ]);
  });

  it('finds one editor for "support categories" and opens it with Enter', async () => {
    renderList();
    await userEvent.type(screen.getByLabelText('Search tools'), 'support categories');
    const links = screen.getAllByRole('link');
    expect(links.map((link) => link.getAttribute('href'))).toEqual([
      '/settings/configuration/support-categories',
    ]);
    await userEvent.keyboard('{Enter}');
    expect(push).toHaveBeenCalledWith('/settings/configuration/support-categories');
  });

  it('clears the search with Escape', async () => {
    renderList();
    const search = screen.getByLabelText('Search tools');
    await userEvent.type(search, 'nothing matches this');
    expect(screen.getByText('No tools match your search.')).toBeInTheDocument();
    await userEvent.keyboard('{Escape}');
    expect(search).toHaveValue('');
  });
});
