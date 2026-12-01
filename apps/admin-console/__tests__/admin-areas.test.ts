import * as turf from '@turf/turf';
import { wktToGeoJSON } from '@terraformer/wkt';
import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/server', () => ({ createClient: vi.fn() }));

const { adminAreas, adminRegion, cityShape, hasAdminAreas, officialRegionFor } =
  await import('@/lib/admin-areas');
const { PREPARERS } = await import('@/lib/configuration/prepare');
const { loadOptionsFor } = await import('@/lib/configuration/options');
const { cities } = await import('@/lib/configuration/resources');

const TZ_ID = 'country-tz';
const MWANZA_ID = 'region-mwanza';

/** A client answering the country and region lookups the prepare hooks make. */
function client(rows: Record<string, unknown>) {
  return {
    from: (table: string) => ({
      select: () => ({
        eq: () => ({ maybeSingle: async () => ({ data: rows[table] ?? null, error: null }) }),
      }),
    }),
  } as never;
}

/** The options query shape used by the Cities page, with an existing Dar region. */
function citiesOptionsClient() {
  const records: Record<string, Record<string, unknown>[]> = {
    countries: [{ id: TZ_ID, name: 'Tanzania', iso_code: 'TZ' }],
    regions: [
      {
        id: 'region-dar',
        country_id: TZ_ID,
        reference_code: null,
        code: 'DSM',
        name: 'Dar es Salaam Region',
        countries: { name: 'Tanzania', iso_code: 'TZ' },
      },
    ],
  };
  return {
    from: (table: string) => ({
      select: () => {
        const response = { data: records[table] ?? [], error: null };
        return {
          order: async () => response,
          then: <T>(resolve: (value: typeof response) => T) =>
            Promise.resolve(response).then(resolve),
        };
      },
    }),
  } as never;
}

describe('official areas', () => {
  it('has the regions and districts of every EAC country, linked by official code', async () => {
    for (const iso of ['TZ', 'KE', 'UG', 'RW']) expect(hasAdminAreas(iso)).toBe(true);
    expect(hasAdminAreas('ZA')).toBe(false);
    const tz = await adminAreas('TZ');
    expect(tz?.regions).toHaveLength(31);
    const mwanza = await adminRegion('TZ', 'TZ19');
    expect(mwanza?.name).toBe('Mwanza');
    expect(mwanza?.districts.map((d) => d.name)).toEqual(
      expect.arrayContaining(['Nyamagana', 'Ilemela']),
    );
    const dar = await adminRegion('TZ', 'TZ07');
    expect(dar?.name).toBe('Dar es Salaam');
    expect(dar?.districts.map((district) => district.name)).toEqual([
      'Ilala',
      'Kigamboni',
      'Kinondoni',
      'Temeke',
      'Ubungo',
    ]);
    expect(tz?.source.licence).toMatch(/CC BY-IGO/);
  });

  it('makes a city from districts: their joined outline and a centre inside it', async () => {
    const result = await cityShape('TZ', 'TZ19', ['TZ1903', 'TZ1906']);
    expect(result.ok).toBe(true);
    if (!result.ok) return;
    const boundary = turf.feature(wktToGeoJSON(result.shape.boundaryWkt) as never);
    expect(result.shape.boundaryWkt).toMatch(/^(MULTI)?POLYGON/);
    expect(
      turf.booleanPointInPolygon(
        [result.shape.longitude, result.shape.latitude],
        boundary as never,
      ),
    ).toBe(true);
    // Mwanza city lies around 2.5°S, 32.9°E.
    expect(result.shape.latitude).toBeGreaterThan(-2.8);
    expect(result.shape.latitude).toBeLessThan(-2.2);
    expect(result.shape.longitude).toBeGreaterThan(32.6);
    expect(result.shape.longitude).toBeLessThan(33.2);
    // Both districts are inside the city.
    for (const code of ['TZ1903', 'TZ1906']) {
      const district = (await adminRegion('TZ', 'TZ19'))!.districts.find((d) => d.code === code)!;
      expect(turf.booleanPointInPolygon(district.centre, boundary as never)).toBe(true);
    }
  });

  it('refuses districts of another region', async () => {
    expect(await cityShape('TZ', 'TZ19', ['TZ0702'])).toEqual({ ok: false, unknown: ['TZ0702'] });
  });

  it('maps the original Dar es Salaam platform region through the JSON alias', async () => {
    const region = officialRegionFor(await adminAreas('TZ'), {
      code: 'DSM',
      name: 'Dar es Salaam Region',
    });
    expect(region?.code).toBe('TZ07');
    expect(region?.districts.map((district) => district.name)).toEqual([
      'Ilala',
      'Kigamboni',
      'Kinondoni',
      'Temeke',
      'Ubungo',
    ]);
  });

  it('builds a current Dar es Salaam boundary from all five district councils', async () => {
    const result = await cityShape('TZ', 'TZ07', [
      'TZ0702',
      'TZ0704',
      'TZ0701',
      'TZ0703',
      'TZ0705',
    ]);
    expect(result.ok).toBe(true);
    if (!result.ok) return;
    expect(result.shape.districts.map((district) => district.name)).toEqual([
      'Ilala',
      'Kigamboni',
      'Kinondoni',
      'Temeke',
      'Ubungo',
    ]);
    expect(result.shape.boundaryWkt).toMatch(/^(MULTI)?POLYGON/);
    expect(result.shape.latitude).toBeGreaterThan(-7.2);
    expect(result.shape.latitude).toBeLessThan(-6.5);
    expect(result.shape.longitude).toBeGreaterThan(39);
    expect(result.shape.longitude).toBeLessThan(39.6);
  });

  it('builds a single multipart Dar district without the RBush runtime path', async () => {
    const result = await cityShape('TZ', 'TZ07', ['TZ0701']);
    expect(result).toMatchObject({ ok: true });
    if (!result.ok) return;
    expect(result.shape.districts[0]).toMatchObject({ code: 'TZ0701', name: 'Kinondoni' });
    expect(result.shape.boundaryWkt).toMatch(/^MULTIPOLYGON/);
  });

  it('gives the city form all five current Dar districts, without changing the region record', async () => {
    const options = await loadOptionsFor(citiesOptionsClient(), cities);
    expect(options.admin_districts).toHaveLength(5);
    expect(options.admin_districts.map((district) => district.label)).toEqual([
      'Ilala',
      'Kigamboni',
      'Kinondoni',
      'Temeke',
      'Ubungo',
    ]);
    expect(options.admin_districts).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          value: 'TZ0704',
          meta: expect.objectContaining({ region_id: 'region-dar', region_reference_code: 'TZ07' }),
        }),
        expect.objectContaining({
          value: 'TZ0705',
          meta: expect.objectContaining({ region_id: 'region-dar', region_reference_code: 'TZ07' }),
        }),
      ]),
    );
  });
});

describe('registering a region', () => {
  it('takes the official region and its name', async () => {
    const result = await PREPARERS.regions(
      { country_id: TZ_ID, reference_code: 'TZ19', name: 'typed', is_active: true },
      { client: client({ countries: { iso_code: 'TZ' } }) },
    );
    expect(result).toMatchObject({ ok: true, values: { reference_code: 'TZ19', name: 'Mwanza' } });
  });

  it('refuses a region of another country, or none when the country has official regions', async () => {
    const tz = client({ countries: { iso_code: 'TZ' } });
    expect(
      await PREPARERS.regions(
        { country_id: TZ_ID, reference_code: 'KE027', name: 'x' },
        { client: tz },
      ),
    ).toMatchObject({
      ok: false,
      fieldErrors: { reference_code: expect.any(String) },
    });
    expect(await PREPARERS.regions({ country_id: TZ_ID, name: 'x' }, { client: tz })).toMatchObject(
      { ok: false },
    );
  });

  it('lets a country without official regions name its own', async () => {
    const result = await PREPARERS.regions(
      { country_id: 'za', reference_code: 'X', name: 'Gauteng' },
      { client: client({ countries: { iso_code: 'ZA' } }) },
    );
    expect(result).toMatchObject({ ok: true, values: { name: 'Gauteng', reference_code: null } });
  });
});

describe('registering a city', () => {
  const mwanza = {
    regions: {
      id: MWANZA_ID,
      country_id: TZ_ID,
      reference_code: 'TZ19',
      countries: { iso_code: 'TZ', default_timezone: 'Africa/Dar_es_Salaam' },
    },
  };

  it('computes the boundary and centre from the districts and defaults the time zone', async () => {
    const result = await PREPARERS.cities(
      {
        country_id: TZ_ID,
        region_id: MWANZA_ID,
        reference_codes: ['TZ1903', 'TZ1906'],
        name: 'Mwanza',
        boundary: 'POLYGON((0 0,1 0,1 1,0 0))',
      },
      { client: client(mwanza) },
    );
    expect(result.ok).toBe(true);
    if (!result.ok) return;
    expect(result.values.timezone).toBe('Africa/Dar_es_Salaam');
    expect(result.values.reference_codes).toEqual(['TZ1903', 'TZ1906']);
    expect(String(result.values.boundary)).not.toContain('0 0');
    expect(Number(result.values.latitude)).toBeLessThan(-2);
  });

  it('uses the JSON alias when an existing Dar region has no official code saved', async () => {
    const dar = {
      regions: {
        id: 'region-dar',
        country_id: TZ_ID,
        reference_code: null,
        code: 'DSM',
        name: 'Dar es Salaam Region',
        countries: { iso_code: 'TZ', default_timezone: 'Africa/Dar_es_Salaam' },
      },
    };
    const result = await PREPARERS.cities(
      {
        country_id: TZ_ID,
        region_id: 'region-dar',
        reference_codes: ['TZ0702', 'TZ0704', 'TZ0701', 'TZ0703', 'TZ0705'],
        name: 'Dar es Salaam',
      },
      { client: client(dar) },
    );
    expect(result).toMatchObject({
      ok: true,
      values: { reference_codes: ['TZ0702', 'TZ0704', 'TZ0701', 'TZ0703', 'TZ0705'] },
    });
  });

  it('needs at least one district, of the city’s own region and country', async () => {
    const none = await PREPARERS.cities(
      { country_id: TZ_ID, region_id: MWANZA_ID, reference_codes: [], name: 'x' },
      { client: client(mwanza) },
    );
    expect(none).toMatchObject({ ok: false, fieldErrors: { reference_codes: expect.any(String) } });
    const other = await PREPARERS.cities(
      { country_id: TZ_ID, region_id: MWANZA_ID, reference_codes: ['TZ0702'], name: 'x' },
      { client: client(mwanza) },
    );
    expect(other).toMatchObject({
      ok: false,
      fieldErrors: { reference_codes: expect.any(String) },
    });
    const wrongCountry = await PREPARERS.cities(
      { country_id: 'ke', region_id: MWANZA_ID, reference_codes: ['TZ1903'], name: 'x' },
      { client: client(mwanza) },
    );
    expect(wrongCountry).toMatchObject({
      ok: false,
      fieldErrors: { region_id: expect.any(String) },
    });
  });

  it('asks for a boundary when the region has no official districts', async () => {
    const plain = {
      regions: {
        id: 'r',
        country_id: 'za',
        reference_code: null,
        countries: { iso_code: 'ZA', default_timezone: 'Africa/Johannesburg' },
      },
    };
    expect(
      await PREPARERS.cities(
        { country_id: 'za', region_id: 'r', name: 'Pretoria' },
        { client: client(plain) },
      ),
    ).toMatchObject({
      ok: false,
      fieldErrors: { boundary: expect.any(String) },
    });
  });
});
