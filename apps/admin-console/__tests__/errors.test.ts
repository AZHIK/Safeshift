import { describe, expect, it } from 'vitest';

import { friendlyError } from '@/lib/errors';

describe('friendlyError', () => {
  it('replaces Postgres wording with plain sentences', () => {
    expect(
      friendlyError('duplicate key value violates unique constraint "cities_slug_key"'),
    ).toMatch(/already exists/);
    expect(
      friendlyError(
        'null value in column "country_id" of relation "cities" violates not-null constraint',
      ),
    ).toBe('Country is required.');
    expect(friendlyError('invalid input syntax for type uuid: "abc"')).toMatch(/Choose it again/);
    expect(
      friendlyError(
        'update or delete on table "countries" violates foreign key constraint "x" on table "cities"',
      ),
    ).toMatch(/still used/);
    expect(friendlyError('permission denied for function admin_record_insert')).toMatch(
      /does not allow/,
    );
  });

  it("says a query fault is the console's, not the person's", () => {
    expect(
      friendlyError(
        "Could not embed because more than one relationship was found for 'admin_roles' and 'profiles'",
      ),
    ).toMatch(/fault in the console/);
  });

  it('keeps the lead-in an action wrote', () => {
    expect(
      friendlyError('Could not onboard fleet: duplicate key value violates unique constraint "x"'),
    ).toBe(
      'Could not onboard fleet: A record with these details already exists. Change the name or code and try again.',
    );
  });

  it('passes messages written for people through unchanged', () => {
    expect(friendlyError('Check registration and owner country')).toBe(
      'Check registration and owner country',
    );
    expect(friendlyError('')).toMatch(/Something went wrong/);
  });
});
