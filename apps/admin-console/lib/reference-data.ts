/**
 * Standard reference data: countries, currencies, languages and time zones.
 *
 * Countries, currencies and languages are never typed by hand. They come
 * from maintained open-source data sets and from the JavaScript runtime's
 * own CLDR data (Intl), the way large platforms handle them:
 *
 *   - countries-list           ISO 3166-1 countries with their ISO 4217
 *                              currencies, ISO 639-1 languages and calling
 *                              codes; ISO 639-1 language names.
 *   - countries-and-timezones  the IANA time zones of each country.
 *   - Intl (CLDR)              display names of currencies, the local currency
 *                              symbol and its ISO 4217 decimal places.
 *
 * Upgrading the two packages is how the lists are updated.
 */

import ct from 'countries-and-timezones';
import {
  countries,
  getEmojiFlag,
  languages,
  type TCountryCode,
  type TLanguageCode,
} from 'countries-list';

export type CountryReference = {
  /** ISO 3166-1 alpha-2, e.g. "TZ". */
  code: string;
  name: string;
  nativeName: string;
  flag: string;
  /** International calling codes, e.g. ["+255"]. */
  phoneCodes: string[];
  /** ISO 4217 codes used in the country, main one first. */
  currencies: string[];
  /** ISO 639-1 codes of the official languages, main one first. */
  languages: string[];
  /** IANA time zones of the country, the country's own zone first. */
  timeZones: string[];
};

export type CurrencyReference = {
  /** ISO 4217, e.g. "TZS". */
  code: string;
  name: string;
  /** The symbol used in the country that issues it, e.g. "TSh". */
  symbol: string;
  /** ISO 4217 minor units, e.g. 2. */
  decimalPlaces: number;
};

export type LanguageReference = {
  /** ISO 639-1, e.g. "sw". */
  code: string;
  name: string;
  nativeName: string;
};

const englishCurrencyNames = new Intl.DisplayNames(['en'], { type: 'currency' });

/**
 * A country's time zones, the country's own first: Tanzania lists
 * Africa/Dar_es_Salaam (its own zone, an alias of Africa/Nairobi) before the
 * shared canonical one, because that is the name its operators expect.
 */
function timeZonesOf(code: string): string[] {
  const country = ct.getCountry(code, { deprecated: true });
  if (!country) return [];
  const own = (zone: string) => {
    const info = ct.getTimezone(zone);
    return Boolean(info && info.countries.length === 1 && info.countries[0] === code);
  };
  return [...country.timezones].sort(
    (a, b) => Number(own(b)) - Number(own(a)) || a.localeCompare(b),
  );
}

/** Every ISO 3166-1 country, by English name. */
export const COUNTRIES: CountryReference[] = (Object.keys(countries) as TCountryCode[])
  .map((code) => {
    const entry = countries[code];
    return {
      code,
      name: entry.name,
      nativeName: entry.native,
      flag: getEmojiFlag(code),
      phoneCodes: entry.phone.map((number) => `+${number}`),
      currencies: entry.currency,
      languages: entry.languages,
      timeZones: timeZonesOf(code),
    };
  })
  .sort((a, b) => a.name.localeCompare(b.name));

const COUNTRY_BY_CODE = new Map(COUNTRIES.map((country) => [country.code, country]));

export function countryReference(code: unknown): CountryReference | undefined {
  return COUNTRY_BY_CODE.get(
    String(code ?? '')
      .trim()
      .toUpperCase(),
  );
}

/** Every ISO 4217 currency the runtime knows. */
export const CURRENCY_CODES: string[] = Intl.supportedValuesOf('currency');
const CURRENCY_SET = new Set(CURRENCY_CODES);

export function isCurrencyCode(code: unknown): boolean {
  return CURRENCY_SET.has(
    String(code ?? '')
      .trim()
      .toUpperCase(),
  );
}

/** A currency's name, local symbol and ISO decimal places. */
export function currencyReference(code: unknown): CurrencyReference | undefined {
  const currency = String(code ?? '')
    .trim()
    .toUpperCase();
  if (!CURRENCY_SET.has(currency)) return undefined;
  // The symbol as written in the country that issues the currency.
  const issuer = COUNTRIES.find((country) => country.currencies[0] === currency);
  const locale = issuer ? `${issuer.languages[0] ?? 'en'}-${issuer.code}` : 'en';
  let format: Intl.NumberFormat;
  try {
    format = new Intl.NumberFormat(locale, { style: 'currency', currency });
  } catch {
    format = new Intl.NumberFormat('en', { style: 'currency', currency });
  }
  return {
    code: currency,
    name: englishCurrencyNames.of(currency) ?? currency,
    symbol: format.formatToParts(1).find((part) => part.type === 'currency')?.value ?? currency,
    decimalPlaces: format.resolvedOptions().maximumFractionDigits ?? 2,
  };
}

/** Every ISO 639-1 language, by English name. */
export const LANGUAGES: LanguageReference[] = (Object.keys(languages) as TLanguageCode[])
  .map((code) => ({ code, name: languages[code].name, nativeName: languages[code].native }))
  .sort((a, b) => a.name.localeCompare(b.name));

const LANGUAGE_BY_CODE = new Map(LANGUAGES.map((language) => [language.code, language]));

export function languageReference(code: unknown): LanguageReference | undefined {
  return LANGUAGE_BY_CODE.get(
    String(code ?? '')
      .trim()
      .toLowerCase(),
  );
}

/** Every IANA time zone, with its UTC offset, by name. */
export const TIME_ZONES: { name: string; offset: string }[] = Object.values(
  ct.getAllTimezones({ deprecated: true }),
)
  .map((zone) => ({ name: zone.name, offset: zone.utcOffsetStr }))
  .sort((a, b) => a.name.localeCompare(b.name));
