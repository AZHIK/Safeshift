'use server';

import type { AuditQuery } from '@/components/configuration/audit-history-button';
import {
  configurationAuditHistory,
  configurationReferences,
  createConfigurationRecord,
  deactivateConfigurationRecord,
  deleteConfigurationRecord,
  listConfigurationRecords,
  updateConfigurationRecord,
} from '@/lib/configuration/action-helpers';
import { cities } from '@/lib/configuration/resources';
import { cityShape } from '@/lib/admin-areas';
import { withAdminPermission } from '@/lib/configuration/server';
import type {
  CityShapePreviewInput,
  CityShapePreviewResult,
  ConfigFieldValues,
  ListFilters,
} from '@/lib/configuration/types';

/** Lists the cities rows. */
export async function listCities(filters: ListFilters) {
  return listConfigurationRecords(cities, filters);
}

/** Creates one cities. */
export async function createCity(values: ConfigFieldValues) {
  return createConfigurationRecord(cities, values);
}

/** Updates one cities. */
export async function updateCity(id: string, values: ConfigFieldValues) {
  return updateConfigurationRecord(cities, id, values);
}

/** Deactivates one cities. */
export async function deactivateCity(id: string, reason: string) {
  return deactivateConfigurationRecord(cities, id, reason);
}

/** Removes one cities. */
export async function deleteCity(id: string) {
  return deleteConfigurationRecord(cities, id);
}

/** Reads the audit trail of one cities. */
export async function getCityAuditHistory(id: string, query: AuditQuery = {}) {
  return configurationAuditHistory(cities, id, query);
}

/** Counts what still references one cities. */
export async function getCityReferences(id: string) {
  return configurationReferences(cities, id);
}

/**
 * Builds a draft city's centre and joined WKT boundary from its official
 * districts. It is a read-only server action so the multi-megabyte boundary
 * files and Turf stay on the server, while the operator sees the fields fill
 * in immediately instead of only after Save.
 */
export async function previewCityShape(
  input: CityShapePreviewInput,
): Promise<CityShapePreviewResult> {
  const countryIsoCode = String(input.countryIsoCode ?? '')
    .trim()
    .toUpperCase();
  const regionReferenceCode = String(input.regionReferenceCode ?? '').trim();
  const districtCodes = [...new Set((input.districtCodes ?? []).map(String).filter(Boolean))];
  if (!countryIsoCode || !regionReferenceCode || districtCodes.length === 0) {
    return { success: false, error: 'Choose a region and at least one district.' };
  }

  const result = await withAdminPermission(cities.permission, async () => {
    const shape = await cityShape(countryIsoCode, regionReferenceCode, districtCodes);
    if (!shape.ok) {
      return {
        success: false,
        error: 'Choose districts that belong to the selected region.',
      } as const;
    }

    return {
      success: true,
      data: {
        // A single district has an official name. A combined city does not:
        // its operator supplies the trading/geographic name deliberately.
        ...(shape.shape.districts.length === 1 ? { name: shape.shape.districts[0].name } : {}),
        ...(input.timezone ? { timezone: input.timezone } : {}),
        latitude: shape.shape.latitude,
        longitude: shape.shape.longitude,
        boundary: shape.shape.boundaryWkt,
        referenceCodes: shape.shape.districts.map((district) => district.code),
      },
    } as const;
  });

  return result.ok ? result.value : { success: false, error: result.error };
}
