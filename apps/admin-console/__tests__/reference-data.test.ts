import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/server', () => ({ createClient: vi.fn() }));

const { COUNTRIES, countryReference, currencyReference, languageReference } =
  await import('@/lib/reference-data');
const { countriesResource } = await import('@/lib/configuration/resources/geography');
const { PREPARERS } = await import('@/lib/configuration/prepare');
type Preparer = import('@/lib/configuration/prepare').Preparer;
const { loadOptionsFor } = await import('@/lib/configuration/options');

/** A client whose ensure functions return ids, and an existing row's code. */
function client(existing?: Record<string, string>) {
  const rpc = vi.fn(async (name: string) => ({
    data: name === 'admin_ensure_currency' ? 'cur-1' : 'lang-1',
    error: null,
  }));
  const from = vi.fn(() => ({
    select: () => ({
      eq: () => ({ maybeSingle: async () => ({ data: existing ?? null, error: null }) }),
    }),
  }));
  return { rpc, from } as unknown as Parameters<Preparer>[1]['client'] & {
    rpc: typeof rpc;
  };
}

describe('reference data', () => {
  it('lists every ISO country with its currency, languages, calling code and own time zone', () => {
    expect(COUNTRIES.length).toBeGreaterThan(240);
    expect(countryReference('tz')).toMatchObject({
      code: 'TZ',
      name: 'Tanzania',
      phoneCodes: ['+255'],
      currencies: ['TZS'],
      languages: ['sw', 'en'],
    });
    expect(countryReference('TZ')?.timeZones[0]).toBe('Africa/Dar_es_Salaam');
    expect(countryReference('XX')).toBeUndefined();
  });

  it('gives currencies their name, local symbol and ISO decimal places', () => {
    expect(currencyReference('tzs')).toEqual({
      code: 'TZS',
      name: 'Tanzanian Shilling',
      symbol: 'TSh',
      decimalPlaces: 2,
    });
    expect(currencyReference('UGX')?.decimalPlaces).toBe(0);
    expect(currencyReference('ABC')).toBeUndefined();
    expect(languageReference('SW')).toEqual({
      code: 'sw',
      name: 'Swahili',
      nativeName: 'Kiswahili',
    });
  });

  it('fills the country form from the chosen country', async () => {
    const options = await loadOptionsFor(client(), countriesResource);
    const tz = options.iso_countries.find((o) => o.value === 'TZ');
    expect(tz?.meta).toEqual({
      name: 'Tanzania',
      phone_code: '+255',
      currency_code: 'TZS',
      language_code: 'sw',
      default_timezone: 'Africa/Dar_es_Salaam',
    });
    expect(options.iso_currencies.some((o) => o.value === 'TZS')).toBe(true);
    expect(options.iso_timezones.some((o) => o.value === 'Africa/Dar_es_Salaam')).toBe(true);
  });
});

describe('saving a country', () => {
  const base = {
    iso_code: 'TZ',
    name: 'Tanzania',
    currency_code: 'TZS',
    language_code: 'sw',
    phone_code: '+255',
    default_timezone: 'Africa/Dar_es_Salaam',
  };

  it('re-derives the identity, adds the currency and language, and stores their ids', async () => {
    const c = client();
    const result = await PREPARERS.countries(
      { ...base, name: 'Typed name', phone_code: '+999' },
      { client: c },
    );
    expect(result).toEqual({
      ok: true,
      values: { ...base, name: 'Tanzania', phone_code: '+255' },
      extra: { default_currency_id: 'cur-1', default_language_id: 'lang-1' },
    });
    expect(c.rpc).toHaveBeenCalledWith('admin_ensure_currency', {
      p_code: 'TZS',
      p_name: 'Tanzanian Shilling',
      p_symbol: 'TSh',
      p_decimal_places: 2,
    });
    expect(c.rpc).toHaveBeenCalledWith('admin_ensure_language', {
      p_code: 'sw',
      p_name: 'Swahili',
      p_native_name: 'Kiswahili',
    });
  });

  it('refuses a country, currency or time zone that is not in the standards', async () => {
    expect(
      await PREPARERS.countries({ ...base, iso_code: 'XX' }, { client: client() }),
    ).toMatchObject({
      ok: false,
      fieldErrors: { iso_code: expect.any(String) },
    });
    expect(
      await PREPARERS.countries({ ...base, currency_code: 'ABC' }, { client: client() }),
    ).toMatchObject({
      ok: false,
      fieldErrors: { currency_code: expect.any(String) },
    });
    expect(
      await PREPARERS.countries(
        { ...base, default_timezone: 'Europe/London' },
        { client: client() },
      ),
    ).toMatchObject({
      ok: false,
      fieldErrors: { default_timezone: expect.stringContaining('Africa/Dar_es_Salaam') },
    });
  });

  it('never turns an existing country into another one', async () => {
    const result = await PREPARERS.countries(
      { ...base, iso_code: 'KE' },
      { client: client({ iso_code: 'TZ' }), id: 'c-1' },
    );
    expect(result).toMatchObject({ ok: false, fieldErrors: { iso_code: expect.any(String) } });
  });
});

describe('currencies and languages pages', () => {
  it('take the name from the standard and keep a chosen symbol and decimal places', async () => {
    const result = await PREPARERS.currencies(
      { code: 'TZS', name: 'typed', symbol: 'TSh', decimal_places: 0, is_active: true },
      { client: client() },
    );
    expect(result).toEqual({
      ok: true,
      values: {
        code: 'TZS',
        name: 'Tanzanian Shilling',
        symbol: 'TSh',
        decimal_places: 0,
        is_active: true,
      },
    });
    const language = await PREPARERS.languages(
      { code: 'sw', name: 'x', native_name: '' },
      { client: client() },
    );
    expect(language).toMatchObject({
      ok: true,
      values: { name: 'Swahili', native_name: 'Kiswahili' },
    });
  });
});
