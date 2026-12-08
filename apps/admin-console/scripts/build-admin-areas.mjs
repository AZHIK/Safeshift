#!/usr/bin/env node
/**
 * Builds the administrative-area reference files the console uses when
 * registering regions and cities: data/admin-areas/<ISO2>.json.
 *
 * Source: the UN OCHA Common Operational Datasets for administrative
 * boundaries (COD-AB), published on the Humanitarian Data Exchange
 * (https://data.humdata.org, dataset "cod-ab-<iso3>"). They are the official
 * boundaries the UN and national statistics offices use, licensed CC BY-IGO,
 * with stable official codes ("P-codes"). Level 1 gives a country's regions,
 * level 2 its districts, and every district names its region's P-code — so
 * the region of a district is read from the data, never guessed from shapes.
 *
 * For every country the script downloads both levels (the current GeoJSON
 * package, or the older per-level shapefiles where that is all there is),
 * simplifies the outlines (about 100 m), computes a centre that lies inside
 * each shape, and records the source, licence and date in the file.
 *
 * Usage (from apps/admin-console):
 *   node scripts/build-admin-areas.mjs            # every country below
 *   node scripts/build-admin-areas.mjs TZ KE      # only these
 *
 * Re-run it to take a newer release; review the printed summary and the diff
 * before committing.
 */

import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import * as turf from '@turf/turf';
import { strFromU8, unzipSync } from 'fflate';
import shp from 'shpjs';

/** East African Community member states: ISO 3166-1 alpha-2 → alpha-3. */
const COUNTRIES = {
  TZ: 'TZA',
  KE: 'KEN',
  UG: 'UGA',
  RW: 'RWA',
  BI: 'BDI',
  SS: 'SSD',
  CD: 'COD',
  SO: 'SOM',
};

/** Official names the source spells badly, per country (official code → name). */
const NAME_FIXES = {
  TZ: { TZ07: 'Dar es Salaam' },
};

const HDX = 'https://data.humdata.org/api/3/action/package_show?id=cod-ab-';
const SIMPLIFY_TOLERANCE = 0.001; // degrees, about 110 m
const PRECISION = 5; // decimal places, about 1 m
const OUT_DIR = join(dirname(fileURLToPath(import.meta.url)), '..', 'data', 'admin-areas');

const STALL_MS = 120_000; // give up when no data arrives for two minutes
const ATTEMPTS = 3;

/**
 * Downloads a URL as JSON or bytes. Large files are streamed with progress;
 * a download that stalls is abandoned and retried.
 */
async function get(url, as = 'json') {
  let lastError;
  for (let attempt = 1; attempt <= ATTEMPTS; attempt++) {
    const controller = new AbortController();
    let timer = setTimeout(() => controller.abort(), STALL_MS);
    const touch = () => {
      clearTimeout(timer);
      timer = setTimeout(() => controller.abort(), STALL_MS);
    };
    try {
      const response = await fetch(url, {
        headers: { 'User-Agent': 'admin-areas-builder/1.0' },
        signal: controller.signal,
      });
      if (!response.ok) throw new Error(`${response.status} ${response.statusText} for ${url}`);
      if (as === 'json') return await response.json();
      const total = Number(response.headers.get('content-length') ?? 0);
      const chunks = [];
      let received = 0;
      let reported = 0;
      for await (const chunk of response.body) {
        touch();
        chunks.push(chunk);
        received += chunk.length;
        if (total > 50e6 && received - reported > 50e6) {
          reported = received;
          console.log(`   … ${(received / 1e6).toFixed(0)} of ${(total / 1e6).toFixed(0)} MB`);
        }
      }
      const bytes = new Uint8Array(received);
      let offset = 0;
      for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.length;
      }
      return bytes;
    } catch (error) {
      lastError = error;
      console.log(
        `   download failed (attempt ${attempt} of ${ATTEMPTS}): ${error?.message ?? error}`,
      );
    } finally {
      clearTimeout(timer);
    }
  }
  throw lastError;
}

/** The value of the first property that exists, for the naming schemes COD-AB uses. */
function prop(properties, level, kind) {
  const keys =
    kind === 'name'
      ? [
          `adm${level}_name`,
          `ADM${level}_EN`,
          `ADM${level}_NAME`,
          `admin${level}Name_en`,
          `ADM${level}_FR`,
        ]
      : [`adm${level}_pcode`, `ADM${level}_PCODE`, `admin${level}Pcode`];
  for (const key of keys) {
    const value = properties?.[key];
    if (value !== undefined && value !== null && String(value).trim() !== '')
      return String(value).trim();
  }
  return null;
}

/** Both levels as GeoJSON feature lists, and where they came from. */
async function download(iso3) {
  const meta = await get(HDX + iso3.toLowerCase());
  if (!meta.success) throw new Error(`no COD-AB dataset for ${iso3}`);
  const pack = meta.result;
  const source = {
    provider: 'UN OCHA COD-AB via HDX',
    dataset: pack.title,
    url: `https://data.humdata.org/dataset/${pack.name}`,
    licence: pack.license_title,
    updated: (pack.last_modified ?? pack.metadata_modified ?? '').slice(0, 10),
  };
  const resources = pack.resources.map((r) => ({ name: String(r.name).toLowerCase(), url: r.url }));

  // Current standard: one zip of GeoJSON files, one per level.
  const geojsonZip = resources.find((r) => r.name.endsWith('admin_boundaries.geojson.zip'));
  if (geojsonZip) {
    // Only levels 1 and 2 are unpacked: some packages also hold very detailed
    // lower levels (DR Congo's is about 600 MB).
    const files = unzipSync(await get(geojsonZip.url, 'bytes'), {
      filter: (file) => /admin[12]\.geojson$/i.test(file.name),
    });
    const layer = (n) => {
      const name = Object.keys(files).find((f) => f.toLowerCase().endsWith(`admin${n}.geojson`));
      if (!name) throw new Error(`admin${n}.geojson missing from ${geojsonZip.name}`);
      return JSON.parse(strFromU8(files[name])).features;
    };
    return { adm1: layer(1), adm2: layer(2), source: { ...source, file: geojsonZip.name } };
  }

  // Older releases: shapefiles, one zip per level or one zip with every level.
  const perLevel = (n) =>
    resources.find((r) => r.name.includes(`admbnda_adm${n}`) && r.name.endsWith('.zip'));
  const layersOf = async (resource) => {
    const parsed = await shp(await get(resource.url, 'bytes'));
    return Array.isArray(parsed) ? parsed : [parsed];
  };
  if (perLevel(1) && perLevel(2)) {
    const [one] = await layersOf(perLevel(1));
    const [two] = await layersOf(perLevel(2));
    return {
      adm1: one.features,
      adm2: two.features,
      source: { ...source, file: `${perLevel(1).name}, ${perLevel(2).name}` },
    };
  }
  const allInOne = resources.find(
    (r) => r.name.endsWith('shp.zip') || (r.name.includes('_shp') && r.name.endsWith('.zip')),
  );
  if (allInOne) {
    const layers = await layersOf(allInOne);
    const pick = (n) =>
      layers.find(
        (l) =>
          prop(l.features[0]?.properties, n, 'name') &&
          !prop(l.features[0]?.properties, n + 1, 'name'),
      );
    const one = pick(1);
    const two = pick(2);
    if (!one || !two) throw new Error(`cannot find levels 1 and 2 in ${allInOne.name}`);
    return { adm1: one.features, adm2: two.features, source: { ...source, file: allInOne.name } };
  }
  throw new Error(`no usable boundary files for ${iso3}`);
}

/** One polygon (outer ring and holes) simplified and rounded, or null if it collapses. */
function tidyPolygon(rings) {
  const out = [];
  for (const [index, ring] of rings.entries()) {
    if (ring.length < 4) {
      if (index === 0) return null;
      continue;
    }
    let simple;
    try {
      simple = turf.simplify(turf.polygon([ring]), {
        tolerance: SIMPLIFY_TOLERANCE,
        highQuality: true,
      });
      simple = turf.truncate(simple, { precision: PRECISION, coordinates: 2 });
    } catch {
      simple = null;
    }
    const coords = simple?.geometry.coordinates[0] ?? [];
    // Drop consecutive duplicates left by rounding; a ring needs 4 points (closed).
    const unique = coords.filter(
      (point, i) => i === 0 || point[0] !== coords[i - 1][0] || point[1] !== coords[i - 1][1],
    );
    if (unique.length < 4) {
      if (index === 0) return null; // an islet smaller than the tolerance
      continue; // a hole smaller than the tolerance
    }
    out.push(unique);
  }
  return out;
}

/**
 * Simplified, rounded geometry. Parts smaller than the tolerance (islets) are
 * dropped; if simplifying loses more than a tenth of the area, the rounded
 * original is kept instead.
 */
function tidy(geometry) {
  const parts = geometry.type === 'Polygon' ? [geometry.coordinates] : geometry.coordinates;
  const kept = parts.map(tidyPolygon).filter(Boolean);
  const simple =
    kept.length === 0
      ? geometry
      : kept.length === 1
        ? { type: 'Polygon', coordinates: kept[0] }
        : { type: 'MultiPolygon', coordinates: kept };
  if (turf.area(turf.feature(simple)) < turf.area(turf.feature(geometry)) * 0.9) {
    return turf.truncate(turf.feature(geometry), { precision: PRECISION, coordinates: 2 }).geometry;
  }
  return simple;
}

/** A centre inside the shape: the centre of mass, or a point on the surface. */
function centreOf(geometry) {
  const feature = turf.feature(geometry);
  let point = turf.centerOfMass(feature);
  if (!turf.booleanPointInPolygon(point, feature)) point = turf.pointOnFeature(feature);
  return point.geometry.coordinates.map((value) => Number(value.toFixed(PRECISION)));
}

const clean = (name) => String(name).replace(/\s+/g, ' ').trim();

async function build(iso2) {
  const iso3 = COUNTRIES[iso2];
  const { adm1, adm2, source } = await download(iso3);

  const regions = new Map();
  for (const feature of adm1) {
    const code = prop(feature.properties, 1, 'pcode');
    const name = prop(feature.properties, 1, 'name');
    if (!code || !name || !feature.geometry) continue;
    regions.set(code, {
      code,
      name: NAME_FIXES[iso2]?.[code] ?? clean(name),
      geometry: feature.geometry,
      districts: [],
    });
  }

  const orphans = [];
  for (const feature of adm2) {
    const code = prop(feature.properties, 2, 'pcode');
    const name = prop(feature.properties, 2, 'name');
    const parent = prop(feature.properties, 1, 'pcode');
    if (!code || !name || !feature.geometry) continue;
    const region = regions.get(parent);
    if (!region) {
      orphans.push(`${name} (${parent})`);
      continue;
    }
    region.districts.push({
      code,
      name: NAME_FIXES[iso2]?.[code] ?? clean(name),
      geometry: feature.geometry,
    });
  }

  const out = {
    country: iso2,
    iso3,
    generatedAt: new Date().toISOString(),
    attribution: `Administrative boundaries: ${source.dataset}, UN OCHA (${source.licence}).`,
    source,
    regions: [...regions.values()]
      .sort((a, b) => a.name.localeCompare(b.name))
      .map((region) => {
        const boundary = tidy(region.geometry);
        return {
          code: region.code,
          name: region.name,
          centre: centreOf(boundary),
          boundary,
          districts: region.districts
            .sort((a, b) => a.name.localeCompare(b.name))
            .map((district) => {
              const shape = tidy(district.geometry);
              return {
                code: district.code,
                name: district.name,
                centre: centreOf(shape),
                boundary: shape,
              };
            }),
        };
      }),
  };

  await mkdir(OUT_DIR, { recursive: true });
  const text = JSON.stringify(out);
  await writeFile(join(OUT_DIR, `${iso2}.json`), text);
  const districts = out.regions.reduce((n, r) => n + r.districts.length, 0);
  const empty = out.regions.filter((r) => r.districts.length === 0).map((r) => r.name);
  console.log(
    `${iso2}: ${out.regions.length} regions, ${districts} districts, ${(text.length / 1024).toFixed(0)} KB, ` +
      `source updated ${source.updated}` +
      (empty.length ? ` — regions without districts: ${empty.join(', ')}` : '') +
      (orphans.length ? ` — districts with an unknown region: ${orphans.join(', ')}` : ''),
  );
}

const wanted = process.argv.slice(2).map((code) => code.toUpperCase());
const codes = wanted.length ? wanted : Object.keys(COUNTRIES);
for (const code of codes) {
  if (!COUNTRIES[code]) {
    console.error(`Unknown country ${code}. Known: ${Object.keys(COUNTRIES).join(', ')}`);
    process.exitCode = 1;
    continue;
  }
  try {
    await build(code);
  } catch (error) {
    console.error(`${code}: ${error instanceof Error ? error.message : error}`);
    process.exitCode = 1;
  }
}
