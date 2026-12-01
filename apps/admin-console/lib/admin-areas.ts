import { existsSync } from 'node:fs';
import { readFile, stat } from 'node:fs/promises';
import { join } from 'node:path';

import { geojsonToWKT } from '@terraformer/wkt';
import * as turf from '@turf/turf';
import type { Feature, MultiPolygon, Point, Polygon } from 'geojson';

/**
 * Official administrative areas: each country's regions (level 1) and their
 * districts (level 2), with outlines and centres, from the UN OCHA
 * administrative boundaries (COD-AB). The files are built by
 * scripts/build-admin-areas.mjs and committed (data/admin-areas), so every
 * environment uses the same data and nothing is fetched from the internet.
 *
 * A region is registered from one level-1 area; a city is built from one or
 * more level-2 districts of its region: its boundary is their union and its
 * centre lies inside it.
 *
 * Server code only: the files are several megabytes and must not reach the
 * browser. The console's forms receive just names and codes.
 */

type Shape = Polygon | MultiPolygon;

export type AdminDistrict = {
  code: string;
  name: string;
  centre: [number, number];
  boundary: Shape;
};
export type AdminRegion = AdminDistrict & {
  /** Existing platform codes and names that identify this official area. */
  aliases?: { codes?: string[]; names?: string[] };
  districts: AdminDistrict[];
};
export type AdminAreas = {
  country: string;
  /** IANA time zone used when a new city is built from these boundaries. */
  defaultTimezone?: string;
  attribution: string;
  source: { dataset: string; url: string; licence: string; updated: string };
  regions: AdminRegion[];
};

/**
 * Where the files are. They are read from disk at run time, never bundled:
 * the console starts in its own folder, or in the repository root (turbo).
 * next.config.ts traces the folder into production builds.
 */
const DIRS = [
  join(process.cwd(), 'data', 'admin-areas'),
  join(process.cwd(), 'apps', 'admin-console', 'data', 'admin-areas'),
];

function fileFor(isoCode: string | null | undefined): string | null {
  const iso = String(isoCode ?? '')
    .trim()
    .toUpperCase();
  if (!/^[A-Z]{2}$/.test(iso)) return null;
  for (const dir of DIRS) {
    const file = join(dir, `${iso}.json`);
    if (existsSync(file)) return file;
  }
  return null;
}

type CachedAreas = {
  file: string;
  modifiedAt: number;
  size: number;
  value: Promise<AdminAreas | null>;
};

const cache = new Map<string, CachedAreas>();

/** A country's official areas, or null when there is no reference file for it. */
export async function adminAreas(isoCode: string | null | undefined): Promise<AdminAreas | null> {
  const iso = String(isoCode ?? '')
    .trim()
    .toUpperCase();
  const file = fileFor(iso);
  if (!file) return null;

  // Options are cached between requests, but an operator can update the
  // bundled boundary JSON while Next dev is running. Refresh on a changed
  // file so the form never keeps serving an old district list until restart.
  const details = await stat(file);
  const cached = cache.get(iso);
  if (
    cached &&
    cached.file === file &&
    cached.modifiedAt === details.mtimeMs &&
    cached.size === details.size
  ) {
    return cached.value;
  }

  const value = readFile(file, 'utf8').then((text) => JSON.parse(text) as AdminAreas);
  const entry: CachedAreas = {
    file,
    modifiedAt: details.mtimeMs,
    size: details.size,
    value,
  };
  // A failed read is not cached, so the next request tries again.
  value.catch(() => {
    if (cache.get(iso) === entry) cache.delete(iso);
  });
  cache.set(iso, entry);
  return value;
}

/** Whether the country has a reference file. */
export function hasAdminAreas(isoCode: string | null | undefined): boolean {
  return fileFor(isoCode) !== null;
}

export async function adminRegion(
  isoCode: string,
  regionCode: string,
): Promise<AdminRegion | undefined> {
  return (await adminAreas(isoCode))?.regions.find((region) => region.code === regionCode);
}

/** Normalize codes and names before matching an existing platform region. */
function areaKey(value: string | null | undefined): string {
  return String(value ?? '')
    .trim()
    .toLocaleLowerCase()
    .replace(/[^a-z0-9]+/g, '');
}

/**
 * Finds an official region for an existing region record without changing the
 * database. Older SafeShift regions can be matched through aliases stored in
 * the bundled JSON; new records use their official P-code directly.
 */
export function officialRegionFor(
  areas: AdminAreas | null | undefined,
  input: { referenceCode?: string | null; code?: string | null; name?: string | null },
): AdminRegion | undefined {
  const reference = String(input.referenceCode ?? '').trim();
  if (reference) return areas?.regions.find((region) => region.code === reference);

  const wanted = new Set([areaKey(input.code), areaKey(input.name)].filter(Boolean));
  if (wanted.size === 0) return undefined;
  return areas?.regions.find((region) => {
    const keys = [
      region.code,
      region.name,
      ...(region.aliases?.codes ?? []),
      ...(region.aliases?.names ?? []),
    ]
      .map(areaKey)
      .filter(Boolean);
    return keys.some((key) => wanted.has(key));
  });
}

export type CityShape = {
  /** Latitude and longitude of a point inside the city. */
  latitude: number;
  longitude: number;
  /** The boundary as WKT, for the database. */
  boundaryWkt: string;
  districts: AdminDistrict[];
};

/**
 * Finds a point inside a boundary without asking Turf to calculate a convex
 * hull for a MultiPolygon. Turf's hull path loads concaveman/RBush, whose
 * CommonJS constructor fails in Next's server bundle. Centre the largest
 * component instead; this is also a better representative point for islands.
 */
function centreInside(boundary: Feature<Shape>): Feature<Point> {
  const parts =
    boundary.geometry.type === 'Polygon'
      ? [boundary.geometry.coordinates]
      : boundary.geometry.coordinates;
  const largest = parts.reduce((current, candidate) =>
    turf.area(turf.polygon(candidate)) > turf.area(turf.polygon(current)) ? candidate : current,
  );

  let centre = turf.centerOfMass(turf.polygon(largest));
  if (!turf.booleanPointInPolygon(centre, boundary)) {
    const centroid = turf.centroid(boundary);
    centre = turf.booleanPointInPolygon(centroid, boundary)
      ? centroid
      : turf.pointOnFeature(boundary);
  }
  return centre;
}

/**
 * The shape of a city made of these districts of a region: the union of
 * their outlines, and a centre inside it. Unknown district codes are
 * returned in `unknown` rather than ignored.
 */
export async function cityShape(
  isoCode: string,
  regionCode: string,
  districtCodes: string[],
): Promise<{ ok: true; shape: CityShape } | { ok: false; unknown: string[] }> {
  const region = await adminRegion(isoCode, regionCode);
  const wanted = [...new Set(districtCodes)];
  const districts = wanted.map((code) =>
    region?.districts.find((district) => district.code === code),
  );
  const unknown = wanted.filter((_, index) => !districts[index]);
  if (!region || unknown.length || districts.length === 0)
    return { ok: false, unknown: unknown.length ? unknown : wanted };

  const found = districts as AdminDistrict[];
  const features = found.map((district) => turf.feature(district.boundary));
  let boundary: Feature<Shape> =
    features.length === 1
      ? features[0]
      : ((turf.union(turf.featureCollection(features)) ?? features[0]) as Feature<Shape>);
  boundary = turf.truncate(boundary, { precision: 5, coordinates: 2 }) as Feature<Shape>;

  const centre = centreInside(boundary);
  const [longitude, latitude] = centre.geometry.coordinates;

  return {
    ok: true,
    shape: {
      latitude: Number(latitude.toFixed(6)),
      longitude: Number(longitude.toFixed(6)),
      boundaryWkt: geojsonToWKT(boundary.geometry),
      districts: found,
    },
  };
}
