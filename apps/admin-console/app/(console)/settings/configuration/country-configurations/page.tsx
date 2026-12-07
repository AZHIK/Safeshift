import { ConfigurationClient } from '@/components/configuration/configuration-client';
import { PageHeader } from '@/components/page-header';
import { requireConfigurationPermission } from '@/lib/configuration/guard';
import { loadOptionsFor } from '@/lib/configuration/options';
import { countryConfigurations } from '@/lib/configuration/resources';
import type { ListFilters } from '@/lib/configuration/types';
import { toView } from '@/lib/configuration/view';
import { createClient } from '@/lib/supabase/server';

import {
  createCountryConfiguration,
  deactivateCountryConfiguration,
  deleteCountryConfiguration,
  getCountryConfigurationAuditHistory,
  getCountryConfigurationReferences,
  listCountryConfigurations,
  updateCountryConfiguration,
} from './actions';

export const dynamic = 'force-dynamic';

export default async function CountryConfigurationsPage() {
  await requireConfigurationPermission('manage_countries');

  const supabase = await createClient();
  const filters: ListFilters = { page: 1, pageSize: 25 };
  const [options, initial] = await Promise.all([
    loadOptionsFor(supabase, countryConfigurations),
    listCountryConfigurations(filters),
  ]);

  return (
    <>
      <PageHeader
        title={countryConfigurations.pluralTitle}
        description={countryConfigurations.description}
      />
      <ConfigurationClient
        actions={{
          list: listCountryConfigurations,
          create: createCountryConfiguration,
          update: updateCountryConfiguration,
          deactivate: deactivateCountryConfiguration,
          remove: deleteCountryConfiguration,
          audit: getCountryConfigurationAuditHistory,
          references: getCountryConfigurationReferences,
        }}
        countries={options.countries ?? []}
        initialPage={initial.page}
        initialRows={initial.rows ?? []}
        initialTotal={initial.total ?? 0}
        options={options}
        view={toView(countryConfigurations)}
      />
    </>
  );
}
