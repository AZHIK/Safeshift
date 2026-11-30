/**
 * Turns a raw database message into a sentence staff can act on.
 *
 * Messages written for people (raised by our own database functions, or
 * composed by an action) pass through unchanged; Postgres' own wording,
 * which names constraints, columns and types, is replaced.
 */

const RULES: { test: RegExp; say: (m: RegExpMatchArray) => string }[] = [
  {
    // PostgREST refusing a query the console built (an embed, a column or a
    // relationship it does not know): a fault in the console, not the input.
    test: /Could not embed|Could not find a relationship|more than one relationship was found|schema cache|column .* does not exist|PGRST2\d\d/i,
    say: () =>
      'This list could not be loaded because of a fault in the console, not anything you did. Tell the console team which page this was.',
  },
  {
    test: /duplicate key value violates unique constraint/i,
    say: () => 'A record with these details already exists. Change the name or code and try again.',
  },
  {
    test: /update or delete on table .* violates foreign key constraint/i,
    say: () =>
      'This record is still used elsewhere. Remove or reassign what uses it first, or deactivate it instead.',
  },
  {
    test: /violates foreign key constraint/i,
    say: () => 'One of the chosen records no longer exists. Refresh the page and choose again.',
  },
  {
    test: /null value in column "([a-z0-9_]+)"/i,
    say: (m) => `${label(m[1])} is required.`,
  },
  {
    test: /violates check constraint/i,
    say: () =>
      'One of the values is outside what is allowed. Check the numbers, dates and choices.',
  },
  {
    test: /invalid input syntax for type (uuid|integer|numeric|bigint|boolean|date|timestamp[a-z ]*)/i,
    say: (m) =>
      /uuid/i.test(m[1])
        ? 'One of the chosen records is not valid. Choose it again from the list.'
        : `One of the values is not a valid ${/date|timestamp/i.test(m[1]) ? 'date' : /bool/i.test(m[1]) ? 'yes/no answer' : 'number'}.`,
  },
  { test: /value too long for type/i, say: () => 'One of the values is too long.' },
  { test: /numeric field overflow|out of range/i, say: () => 'One of the numbers is too large.' },
  {
    test: /permission denied|insufficient[_ ]privilege|row-level security/i,
    say: () => 'Your role does not allow this action, or not in this country or city.',
  },
  {
    test: /JWT expired|invalid JWT|session.*(expired|missing)/i,
    say: () => 'Your session has expired. Sign in again.',
  },
  {
    test: /query returned no rows|no rows returned|PGRST116/i,
    say: () => 'That record no longer exists, or is outside your territory. Refresh the page.',
  },
  {
    test: /fetch failed|ECONNREFUSED|ETIMEDOUT|network/i,
    say: () => 'The server could not be reached. Try again.',
  },
];

function label(column: string): string {
  const base = column.replace(/_id$/, '').replace(/_/g, ' ');
  return base.charAt(0).toUpperCase() + base.slice(1);
}

export function friendlyError(message: string | null | undefined): string {
  const text = String(message ?? '').trim();
  if (!text) return 'Something went wrong. Try again.';
  for (const rule of RULES) {
    const match = text.match(rule.test);
    if (match) {
      // Keep any lead-in an action wrote ("Could not save the fleet: ...").
      const lead = text.slice(0, match.index ?? 0).match(/^(.*?[^:]):\s*$/);
      return lead ? `${lead[1]}: ${rule.say(match)}` : rule.say(match);
    }
  }
  return text;
}
