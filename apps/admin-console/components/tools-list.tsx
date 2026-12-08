'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useId, useMemo, useState } from 'react';

import type { NavLink, Tool, ToolGroupId } from '@/lib/navigation';

type Group = { id: ToolGroupId; label: string };
type ToolItem = Tool & { subgroup?: string };

function matches(tool: { label: string; keywords?: string }, words: string[]): boolean {
  const text = `${tool.label} ${tool.keywords ?? ''}`.toLowerCase();
  return words.every((word) => text.includes(word));
}

/**
 * The searchable All tools list. The person's work links come first; the
 * group buttons narrow the list, and a search looks through every group.
 */
export function ToolsList({
  work,
  tools,
  groups,
  initialGroup,
}: {
  work: NavLink[];
  tools: ToolItem[];
  groups: Group[];
  initialGroup: ToolGroupId | null;
}) {
  const router = useRouter();
  const searchId = useId();
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState<ToolGroupId | null>(initialGroup);

  const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const searching = words.length > 0;

  const sections = useMemo(() => {
    const all: { id: ToolGroupId; label: string; items: NavLink[] }[] = [];
    if (work.length > 0) all.push({ id: 'work', label: 'Your work', items: work });
    for (const entry of groups) {
      if (entry.id === 'work') continue;
      const items = tools.filter((tool) => tool.group === entry.id);
      if (items.length > 0) all.push({ id: entry.id, label: entry.label, items });
    }
    return all;
  }, [groups, tools, work]);

  const visible = searching
    ? sections
        .filter((section) => section.id !== 'work')
        .map((section) => ({
          ...section,
          items: tools.filter((t) => t.group === section.id && matches(t, words)),
        }))
        .filter((section) => section.items.length > 0)
    : sections.filter((section) => group === null || section.id === group);

  const firstResult = visible[0]?.items[0];
  const resultCount = visible.reduce((sum, section) => sum + section.items.length, 0);

  return (
    <div className="tools">
      <div className="tools-search">
        <label className="field" htmlFor={searchId}>
          Search tools
          <input
            autoComplete="off"
            className="input"
            id={searchId}
            onChange={(event) => setQuery(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && searching && firstResult) {
                event.preventDefault();
                router.push(firstResult.href);
              }
              if (event.key === 'Escape') setQuery('');
            }}
            placeholder="For example: support categories"
            type="search"
            value={query}
          />
        </label>
        <p aria-live="polite" className="small muted">
          {searching
            ? resultCount === 0
              ? 'No tools match your search.'
              : `${resultCount} ${resultCount === 1 ? 'tool' : 'tools'} found. Press Enter to open the first one.`
            : ''}
        </p>
      </div>

      {!searching ? (
        <div className="tools-groups" role="group" aria-label="Show a group of tools">
          <button
            aria-pressed={group === null}
            className="filter-chip"
            onClick={() => setGroup(null)}
            type="button"
          >
            All
          </button>
          {sections.map((section) => (
            <button
              aria-pressed={group === section.id}
              className="filter-chip"
              key={section.id}
              onClick={() => setGroup(section.id)}
              type="button"
            >
              {section.label}
            </button>
          ))}
        </div>
      ) : null}

      <div className="tools-sections">
        {visible.map((section) => (
          <section
            aria-labelledby={`${searchId}-${section.id}`}
            className="card card-pad"
            key={section.id}
          >
            <h2 className="card-title" id={`${searchId}-${section.id}`}>
              {section.label}
            </h2>
            {section.id === 'settings' ? (
              <div className="tools-subgroups">
                {[
                  ...new Set(
                    section.items.map(
                      (item) =>
                        tools.find((tool) => tool.href === item.href)?.subgroup ??
                        'General settings',
                    ),
                  ),
                ].map((subgroup) => (
                  <div className="tools-subgroup" key={subgroup}>
                    <h3 className="tools-subgroup-title">{subgroup}</h3>
                    <ul className="tools-links">
                      {section.items
                        .filter(
                          (item) =>
                            (tools.find((tool) => tool.href === item.href)?.subgroup ??
                              'General settings') === subgroup,
                        )
                        .map((item) => (
                          <li key={item.href}>
                            <Link className="tools-link" href={item.href}>
                              {item.label}
                            </Link>
                          </li>
                        ))}
                    </ul>
                  </div>
                ))}
              </div>
            ) : (
              <ul className="tools-links">
                {section.items.map((item) => (
                  <li key={item.href}>
                    <Link className="tools-link" href={item.href}>
                      {item.label}
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </section>
        ))}
      </div>
    </div>
  );
}
