import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

import { describe, expect, it } from 'vitest';

/**
 * Guards the console's queries against PostgREST embed errors, which only
 * show up at run time on the page ("Could not embed because more than one
 * relationship was found…", "Could not find a relationship…").
 *
 * The foreign keys come from the migrations; the queries from the source:
 * `.from('t').select('…')`, configuration `selectSpec`s and option `rows()`.
 * An embed of a table linked more than once must name the link
 * (`profiles!profile_id(...)`); an embed with no link at all is a typo.
 */

const ROOT = join(__dirname, '..');
const MIGRATIONS = join(ROOT, '..', '..', 'supabase', 'migrations');

function foreignKeys(): Map<string, Set<string>> {
  const links = new Map<string, Set<string>>();
  const add = (from: string, to: string, column: string) => {
    const key = `${from}|${to}`;
    if (!links.has(key)) links.set(key, new Set());
    links.get(key)!.add(column.replace(/\s/g, ''));
  };
  const sql = readdirSync(MIGRATIONS)
    .filter((f) => f.endsWith('.sql'))
    .sort()
    .map((f) => readFileSync(join(MIGRATIONS, f), 'utf8'))
    .join('\n')
    .replace(/--[^\n]*/g, '');
  for (const m of sql.matchAll(
    /create\s+table\s+(?:if\s+not\s+exists\s+)?public\.(\w+)\s*\(([\s\S]*?)\n\s*\)\s*;/g,
  )) {
    for (const part of m[2].split(/,\s*\n/)) {
      const line = part.trim();
      const fk = line.match(
        /^(?:constraint\s+\S+\s+)?foreign\s+key\s*\(([^)]*)\)\s*references\s+public\.(\w+)/,
      );
      if (fk) add(m[1], fk[2], fk[1]);
      else if (!/^(constraint|primary|unique|check|exclude)\b/.test(line)) {
        const col = line.match(/^(\w+)\s+[a-z][\s\S]*?references\s+public\.(\w+)/);
        if (col) add(m[1], col[2], col[1]);
      }
    }
  }
  for (const m of sql.matchAll(
    /alter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?public\.(\w+)\s+add\s+(?:constraint\s+\S+\s+)?foreign\s+key\s*\(([^)]*)\)\s*references\s+public\.(\w+)/g,
  ))
    add(m[1], m[3], m[2]);
  for (const m of sql.matchAll(
    /alter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?public\.(\w+)\s+add\s+column\s+(?:if\s+not\s+exists\s+)?(\w+)[^;]*?references\s+public\.(\w+)/g,
  ))
    add(m[1], m[3], m[2]);
  return links;
}

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(entry.name) ? [path] : [];
  });
}

type Query = { file: string; table: string; select: string };

function queries(): Query[] {
  const found: Query[] = [];
  for (const file of ['app', 'lib', 'components'].flatMap((d) => sourceFiles(join(ROOT, d)))) {
    const text = readFileSync(file, 'utf8');
    const consts = new Map(
      [...text.matchAll(/const\s+(\w+)\s*=\s*['`]([^'`]*)['`]/g)].map((m) => [m[1], m[2]]),
    );
    const rel = file.slice(ROOT.length + 1);
    for (const m of text.matchAll(
      /from\(\s*'(\w+)'\s*\)\s*\.select\(\s*(?:(['`])([\s\S]*?)\2|(\w+)\s*[,)])/g,
    )) {
      const select = m[3] ?? consts.get(m[4]);
      if (select) found.push({ file: rel, table: m[1], select });
    }
    for (const m of text.matchAll(/rows\(\s*\w+\s*,\s*'(\w+)'\s*,\s*'([^']*)'/g))
      found.push({ file: rel, table: m[1], select: m[2] });
    // A configuration resource: its selectSpec reads its own table.
    for (const m of text.matchAll(/selectSpec:\s*'([^']*)'/g)) {
      const start = m.index ?? 0;
      const before = [...text.slice(0, start).matchAll(/table:\s*'(\w+)'/g)].pop();
      const after = text.slice(start).match(/table:\s*'(\w+)'/);
      const table =
        before && (!after || start - (before.index ?? 0) <= (after.index ?? Infinity))
          ? before[1]
          : after?.[1];
      if (table) found.push({ file: rel, table, select: m[1] });
    }
  }
  return found;
}

/** Each embed in a select string, with the table it is read from. */
function embeds(select: string, table: string): { from: string; to: string; hinted: boolean }[] {
  const out: { from: string; to: string; hinted: boolean }[] = [];
  const walk = (text: string, from: string) => {
    const re = /(?:(\w+)\s*:\s*)?(\w+)(!\w+)?(?:!inner|!left)?\s*\(/g;
    let m: RegExpExecArray | null;
    while ((m = re.exec(text))) {
      if (m.index > 0 && /\w/.test(text[m.index - 1])) continue;
      let depth = 1;
      let end = re.lastIndex;
      while (end < text.length && depth)
        depth += text[end++] === '(' ? 1 : text[end - 1] === ')' ? -1 : 0;
      out.push({ from, to: m[2], hinted: Boolean(m[3]) });
      walk(text.slice(re.lastIndex, end - 1), m[2]);
      re.lastIndex = end;
    }
  };
  walk(select, table);
  return out;
}

describe('query embeds', () => {
  const links = foreignKeys();
  const count = (a: string, b: string) =>
    (links.get(`${a}|${b}`)?.size ?? 0) + (a === b ? 0 : (links.get(`${b}|${a}`)?.size ?? 0));
  const all = queries();

  it('finds the queries and the foreign keys', () => {
    expect(all.length).toBeGreaterThan(30);
    expect(count('admin_roles', 'profiles')).toBe(2);
  });

  it('names the link whenever two tables are linked more than once, and embeds only linked tables', () => {
    const problems = all.flatMap((q) =>
      embeds(q.select, q.table)
        .filter((e) => !e.hinted && count(e.from, e.to) !== 1)
        .map((e) =>
          count(e.from, e.to) === 0
            ? `${q.file}: ${e.from} has no link to ${e.to}`
            : `${q.file}: ${e.from} → ${e.to} is linked ${count(e.from, e.to)} times; write ${e.to}!<column>(…)`,
        ),
    );
    expect(problems).toEqual([]);
  });

  // Their row policy writes a PDPC access-log row on every staff read
  // (migration 0115). A table query is a read-only GET, so the log insert
  // fails and so does the page ("cannot execute INSERT in a read-only
  // transaction"). Read them through the admin_* functions that log.
  const LOGGED = ['profiles', 'driver_documents', 'vehicle_documents', 'driver_locations'];
  // Reading one's own row writes no log entry.
  const OWN_ROW_ONLY = new Set(['lib/auth.ts']);

  it('never reads tables whose reads are access-logged with a plain query', () => {
    const problems = all.flatMap((q) => [
      ...(LOGGED.includes(q.table) && !OWN_ROW_ONLY.has(q.file)
        ? [`${q.file}: reads ${q.table} directly`]
        : []),
      ...embeds(q.select, q.table)
        .filter((e) => LOGGED.includes(e.to))
        .map((e) => `${q.file}: embeds ${e.to} in ${q.table}`),
    ]);
    expect(problems).toEqual([]);
  });
});
