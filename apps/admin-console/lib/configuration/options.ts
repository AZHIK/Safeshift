/**
 * The option lists the configuration forms offer.
 *
 * A page loads only the option sets its own form needs. The loader keys
 * match the `optionsKey` declared on the fields in `resources/`.
 */

import { adminAreas, officialRegionFor } from '@/lib/admin-areas';
import type { SupabaseClient } from '@supabase/supabase-js';

import {
  COUNTRIES,
  CURRENCY_CODES,
  currencyReference,
  LANGUAGES,
  TIME_ZONES,
} from '@/lib/reference-data';

import type { ConfigOption, ConfigResource } from './types';

type OptionLoader = (client: SupabaseClient) => Promise<ConfigOption[]>;

async function rows(
  client: SupabaseClient,
  table: string,
  select: string,
  order?: string,
): Promise<Record<string, unknown>[]> {
  const query = client.from(table).select(select);
  const { data, error } = order ? await query.order(order) : await query;
  if (error) return [];
  return (data ?? []) as unknown as unknown as Record<string, unknown>[];
}

const loaders: Record<string, OptionLoader> = {
  // Standard reference data (lib/reference-data.ts): what a country,
  // currency, language or time zone may be. Picking a country fills the
  // fields that name a key of its metadata (ConfigField.autofillFrom).
  iso_countries: async () =>
    COUNTRIES.map((country) => ({
      value: country.code,
      label: `${country.flag} ${country.name}`,
      secondary: country.code,
      meta: {
        name: country.name,
        phone_code: country.phoneCodes[0] ?? null,
        currency_code: country.currencies[0] ?? null,
        language_code: country.languages[0] ?? null,
        default_timezone: country.timeZones[0] ?? null,
      },
    })),
  iso_currencies: async () =>
    CURRENCY_CODES.map((code) => {
      const currency = currencyReference(code)!;
      return {
        value: code,
        label: `${code} — ${currency.name}`,
        meta: {
          name: currency.name,
          symbol: currency.symbol,
          decimal_places: currency.decimalPlaces,
        },
      };
    }),
  iso_languages: async () =>
    LANGUAGES.map((language) => ({
      value: language.code,
      label: `${language.name} (${language.nativeName})`,
      secondary: language.code,
      meta: { name: language.name, native_name: language.nativeName },
    })),
  iso_timezones: async () =>
    TIME_ZONES.map((zone) => ({ value: zone.name, label: `${zone.name} (UTC${zone.offset})` })),
  fleets: async (client) =>
    (await rows(client, 'fleets', 'id,name', 'name')).map((row) => ({
      value: String(row.id),
      label: String(row.name),
    })),
  pricing_versions: async (client) =>
    (
      await rows(
        client,
        'pricing_plan_versions',
        'id,version_number,pricing_plans(name)',
        'version_number',
      )
    ).map((row) => ({
      value: String(row.id),
      label: `${(row.pricing_plans as { name: string }).name} · v${row.version_number}`,
    })),
  role_definitions: async (client) =>
    (await rows(client, 'admin_role_definitions', 'role_name,label', 'label')).map((row) => ({
      value: String(row.role_name),
      label: String(row.label),
    })),
  countries: async (client) =>
    (await rows(client, 'countries', 'id, name, iso_code', 'name')).map((row) => ({
      value: String(row.id),
      label: String(row.name),
      secondary: String(row.iso_code ?? ''),
    })),

  languages: async (client) =>
    (await rows(client, 'languages', 'id, code, name, native_name', 'name')).map((row) => ({
      value: String(row.id),
      label: String(row.native_name ? `${row.name} (${row.native_name})` : row.name),
      secondary: String(row.code ?? ''),
    })),

  cities: async (client) =>
    (await rows(client, 'cities', 'id, name, country_id, countries(name, iso_code)', 'name')).map(
      (row) => {
        const country = row.countries as { name?: string; iso_code?: string } | null;
        return {
          value: String(row.id),
          label: String(row.name),
          secondary: country ? `${country.name} (${country.iso_code})` : '',
        };
      },
    ),

  regions: async (client) =>
    (
      await rows(client, 'regions', 'id, name, code, country_id, countries(name, iso_code)', 'name')
    ).map((row) => {
      const country = row.countries as { name?: string; iso_code?: string } | null;
      return {
        value: String(row.id),
        label: String(row.name),
        secondary: country ? `${country.name} (${country.iso_code})` : String(row.code ?? ''),
        meta: { country_id: String(row.country_id) },
      };
    }),

  // Official areas (lib/admin-areas.ts) for the platform's countries: a
  // region is chosen from its country's level-1 areas, a city from its
  // region's level-2 districts. Only names and codes go to the browser.
  admin_regions: async (client) => {
    const countries = await rows(client, 'countries', 'id, iso_code', 'name');
    const lists = await Promise.all(
      countries.map(async (country) => {
        const areas = await adminAreas(String(country.iso_code ?? ''));
        return (areas?.regions ?? []).map((region) => ({
          value: region.code,
          label: region.name,
          secondary: region.code,
          meta: { country_id: String(country.id), name: region.name },
        }));
      }),
    );
    return lists.flat();
  },
  admin_districts: async (client) => {
    const regions = await rows(
      client,
      'regions',
      'id, reference_code, code, name, countries(iso_code)',
      'name',
    );
    const lists = await Promise.all(
      regions.map(async (row) => {
        const iso = (row.countries as { iso_code?: string } | null)?.iso_code;
        if (!iso) return [];
        const areas = await adminAreas(iso);
        const region = officialRegionFor(areas, {
          referenceCode: String(row.reference_code ?? ''),
          code: String(row.code ?? ''),
          name: String(row.name ?? ''),
        });
        return (region?.districts ?? []).map((district) => ({
          value: district.code,
          label: district.name,
          secondary: district.code,
          meta: {
            region_id: String(row.id),
            country_iso_code: iso,
            region_reference_code: region?.code,
            timezone: areas?.defaultTimezone ?? null,
          },
        }));
      }),
    );
    return lists.flat();
  },

  service_zones: async (client) =>
    (await rows(client, 'service_zones', 'id, name, city_id, cities(name)', 'name')).map((row) => {
      const city = row.cities as { name?: string } | null;
      return {
        value: String(row.id),
        label: String(row.name),
        secondary: city ? String(city.name) : '',
      };
    }),

  neighborhoods: async (client) =>
    (await rows(client, 'neighborhoods', 'id, name, city_id', 'name')).map((row) => ({
      value: String(row.id),
      label: String(row.name),
    })),

  currencies: async (client) =>
    (await rows(client, 'currencies', 'id, code, name, symbol', 'code')).map((row) => ({
      value: String(row.code),
      label: `${row.code} — ${row.name}`,
      secondary: String(row.symbol ?? ''),
    })),

  // The currency id, for the columns that reference currencies(id) rather
  // than the three-letter code.
  currency_ids: async (client) =>
    (await rows(client, 'currencies', 'id, code, name, symbol', 'code')).map((row) => ({
      value: String(row.id),
      label: `${row.code} — ${row.name}`,
      secondary: String(row.symbol ?? ''),
    })),

  vehicle_types: async (client) =>
    (await rows(client, 'vehicle_types', 'id, code, name, is_active', 'display_order')).map(
      (row) => ({
        value: String(row.id),
        label: String(row.name),
        secondary: String(row.code ?? ''),
      }),
    ),

  vehicle_makes: async (client) =>
    (await rows(client, 'vehicle_makes', 'id, name', 'name')).map((row) => ({
      value: String(row.id),
      label: String(row.name),
    })),

  vehicle_equipment: async (client) =>
    (await rows(client, 'vehicle_equipment_catalog', 'id, code, name', 'code')).map((row) => ({
      value: String(row.code),
      label: String(row.name),
      secondary: String(row.code ?? ''),
    })),

  cargo_categories: async (client) =>
    (await rows(client, 'cargo_categories', 'id, name, parent_category_id', 'display_order')).map(
      (row) => ({
        value: String(row.id),
        label: String(row.name),
      }),
    ),

  cargo_root_categories: async (client) =>
    (await rows(client, 'cargo_categories', 'id, name', 'display_order'))
      .filter((row) => row.parent_category_id === null || row.parent_category_id === undefined)
      .map((row) => ({
        value: String(row.id),
        label: String(row.name),
      })),

  cargo_types: async (client) =>
    (await rows(client, 'cargo_types', 'id, code, name', 'display_order')).map((row) => ({
      value: String(row.id),
      label: String(row.name),
      secondary: String(row.code ?? ''),
    })),

  vehicle_type_codes: async (client) =>
    (await rows(client, 'vehicle_types', 'code', 'code')).map((row) => ({
      value: String(row.code),
      label: String(row.code),
    })),

  document_codes: async (client) =>
    (await rows(client, 'document_types', 'code, name', 'code')).map((row) => ({
      value: String(row.code),
      label: String(row.name),
      secondary: String(row.code ?? ''),
    })),

  permissions: async (client) =>
    (
      await rows(
        client,
        'admin_permissions_catalog',
        'permission_key, description, category',
        'permission_key',
      )
    ).map((row) => ({
      value: String(row.permission_key),
      label: String(row.permission_key),
      secondary: String(row.description ?? ''),
    })),

  // Accounts to try a feature flag with. Read through the logged search
  // function: a plain profiles query fails, because its access log cannot be
  // written in a read-only query.
  profiles: async (client) => {
    const { data, error } = await client.rpc('admin_search_profiles', {
      p_query: '',
      p_limit: 100,
    });
    if (error) return [];
    return (
      (data ?? []) as {
        profile_id: string;
        full_name: string | null;
        display_name: string | null;
        email: string | null;
        phone: string | null;
        primary_role: string | null;
      }[]
    ).map((row) => ({
      value: String(row.profile_id),
      label: String(row.full_name ?? row.display_name ?? row.email ?? row.phone ?? row.profile_id),
      secondary: [row.primary_role, row.email ?? row.phone].filter(Boolean).join(' · '),
    }));
  },
};

/** The option keys a resource's form needs. */
export function requiredOptionKeys(resource: ConfigResource): string[] {
  const keys = new Set<string>();
  for (const field of resource.fields) {
    if (field.optionsKey) keys.add(field.optionsKey);
  }
  for (const filter of resource.filters ?? []) {
    if (filter.optionsKey) keys.add(filter.optionsKey);
  }
  return [...keys];
}

/** Loads the option lists a resource's form needs. */
export async function loadOptionsFor(
  client: SupabaseClient,
  resource: ConfigResource,
): Promise<Record<string, ConfigOption[]>> {
  const keys = requiredOptionKeys(resource);
  const entries = await Promise.all(
    keys.map(async (key) => {
      const loader = loaders[key];
      if (!loader) return [key, [] as ConfigOption[]] as const;
      return [key, await loader(client)] as const;
    }),
  );
  return Object.fromEntries(entries);
}
