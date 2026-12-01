/**
 * Server-side checks that run before a configuration record is saved (see
 * ConfigResource and server.ts): they re-derive values from reference data so
 * the browser's copy is never trusted, refuse what does not belong, and add
 * columns the form does not carry.
 *
 * They live here, keyed by table, rather than on the resource definitions,
 * because the definitions also reach the browser (the menu imports them)
 * while these use server-only data: the ISO standards (lib/reference-data.ts)
 * and the official administrative areas (lib/admin-areas.ts).
 */

import {
  adminAreas,
  adminRegion,
  cityShape,
  hasAdminAreas,
  officialRegionFor,
} from '@/lib/admin-areas';
import { countryReference, currencyReference, languageReference } from '@/lib/reference-data';

import type { ConfigFieldValues, PrepareContext, PrepareResult } from './types';

export type Preparer = (values: ConfigFieldValues, ctx: PrepareContext) => Promise<PrepareResult>;

export const PREPARERS: Record<string, Preparer> = {
  countries: async (values, { client, id }): Promise<PrepareResult> => {
    const country = countryReference(values.iso_code);
    if (!country) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { iso_code: 'Choose a country from the list.' },
      };
    }
    if (id) {
      const { data } = await client.from('countries').select('iso_code').eq('id', id).maybeSingle();
      if (data && String(data.iso_code).trim() !== country.code) {
        return {
          ok: false,
          error: 'A country cannot be turned into another country.',
          fieldErrors: { iso_code: 'Deactivate this country and add the other one instead.' },
        };
      }
    }
    const currency = currencyReference(values.currency_code);
    if (!currency) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { currency_code: 'Choose an ISO 4217 currency.' },
      };
    }
    const language = languageReference(values.language_code);
    if (!language) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { language_code: 'Choose a language from the list.' },
      };
    }
    const zone = String(values.default_timezone ?? '');
    if (!country.timeZones.includes(zone)) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: {
          default_timezone: `Choose a time zone of ${country.name}: ${country.timeZones.join(', ')}.`,
        },
      };
    }
    const phone = String(values.phone_code ?? '').trim();

    // The currency and language rows, added from the reference data when the
    // platform does not have them yet (migration 0196).
    const [{ data: currencyId, error: currencyError }, { data: languageId, error: languageError }] =
      await Promise.all([
        client.rpc('admin_ensure_currency', {
          p_code: currency.code,
          p_name: currency.name,
          p_symbol: currency.symbol,
          p_decimal_places: currency.decimalPlaces,
        }),
        client.rpc('admin_ensure_language', {
          p_code: language.code,
          p_name: language.name,
          p_native_name: language.nativeName,
        }),
      ]);
    if (currencyError || languageError || !currencyId || !languageId) {
      return {
        ok: false,
        error: 'The country’s currency or language could not be added. Check your permissions.',
      };
    }

    return {
      ok: true,
      values: {
        ...values,
        iso_code: country.code,
        name: country.name,
        phone_code: country.phoneCodes.includes(phone) ? phone : (country.phoneCodes[0] ?? null),
        default_timezone: zone,
      },
      extra: { default_currency_id: currencyId, default_language_id: languageId },
    };
  },
  currencies: async (values, { client, id }): Promise<PrepareResult> => {
    const currency = currencyReference(values.code);
    if (!currency)
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { code: 'Choose an ISO 4217 currency.' },
      };
    if (id) {
      const { data } = await client.from('currencies').select('code').eq('id', id).maybeSingle();
      if (data && data.code !== currency.code)
        return {
          ok: false,
          error: 'A currency cannot be turned into another currency.',
          fieldErrors: { code: 'Add the other currency instead.' },
        };
    }
    const symbol = String(values.symbol ?? '').trim() || currency.symbol;
    const decimals = Number(values.decimal_places);
    return {
      ok: true,
      values: {
        ...values,
        code: currency.code,
        name: currency.name,
        symbol,
        decimal_places:
          Number.isInteger(decimals) && decimals >= 0 && decimals <= 4
            ? decimals
            : currency.decimalPlaces,
      },
    };
  },
  languages: async (values, { client, id }): Promise<PrepareResult> => {
    const language = languageReference(values.code);
    if (!language)
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { code: 'Choose a language from the list.' },
      };
    if (id) {
      const { data } = await client.from('languages').select('code').eq('id', id).maybeSingle();
      if (data && String(data.code).trim() !== language.code)
        return {
          ok: false,
          error: 'A language cannot be turned into another language.',
          fieldErrors: { code: 'Add the other language instead.' },
        };
    }
    return {
      ok: true,
      values: {
        ...values,
        code: language.code,
        name: language.name,
        native_name: language.nativeName,
      },
    };
  },
  regions: async (values, { client }): Promise<PrepareResult> => {
    const { data: country } = await client
      .from('countries')
      .select('iso_code')
      .eq('id', String(values.country_id ?? ''))
      .maybeSingle();
    if (!country) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { country_id: 'Choose a country.' },
      };
    }
    const iso = String(country.iso_code);
    if (!hasAdminAreas(iso)) {
      // No official areas for this country: the name is typed.
      return { ok: true, values: { ...values, reference_code: null } };
    }
    const region = values.reference_code
      ? await adminRegion(iso, String(values.reference_code))
      : undefined;
    if (!region) {
      return {
        ok: false,
        error: 'Please correct the highlighted fields.',
        fieldErrors: { reference_code: 'Choose one of the country’s official regions.' },
      };
    }
    return { ok: true, values: { ...values, reference_code: region.code, name: region.name } };
  },
  cities: async (values, { client }): Promise<PrepareResult> => {
    const fail = (field: string, message: string): PrepareResult => ({
      ok: false,
      error: 'Please correct the highlighted fields.',
      fieldErrors: { [field]: message },
    });
    const { data: region } = await client
      .from('regions')
      .select('id, country_id, reference_code, code, name, countries(iso_code, default_timezone)')
      .eq('id', String(values.region_id ?? ''))
      .maybeSingle();
    if (!region || String(region.country_id) !== String(values.country_id)) {
      return fail('region_id', 'Choose a region of the chosen country.');
    }
    const country = region.countries as unknown as {
      iso_code: string;
      default_timezone: string | null;
    } | null;
    const timezone = String(values.timezone ?? '').trim() || country?.default_timezone || null;
    if (!timezone) return fail('timezone', 'Choose the city’s time zone.');
    const codes = (Array.isArray(values.reference_codes) ? values.reference_codes : []).map(String);

    const officialRegion = country
      ? officialRegionFor(await adminAreas(country.iso_code), {
          referenceCode: region.reference_code,
          code: region.code,
          name: region.name,
        })
      : undefined;
    if (officialRegion && country) {
      if (codes.length === 0) return fail('reference_codes', 'Tick at least one district.');
      const result = await cityShape(country.iso_code, officialRegion.code, codes);
      if (!result.ok) return fail('reference_codes', 'Choose districts of the chosen region.');
      return {
        ok: true,
        values: {
          ...values,
          timezone,
          reference_codes: result.shape.districts.map((district) => district.code),
          latitude: result.shape.latitude,
          longitude: result.shape.longitude,
          boundary: result.shape.boundaryWkt,
        },
      };
    }

    // A region without official districts: the boundary is typed or drawn.
    if (!String(values.boundary ?? '').trim()) {
      return fail('boundary', 'Enter the boundary: without it the city cannot take bookings.');
    }
    return { ok: true, values: { ...values, timezone, reference_codes: [] } };
  },
};
