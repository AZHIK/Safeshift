-- ============================================================================
-- SafeShift — Migration 0197
-- Regions and cities record the official areas they were created from.
--
-- The console registers regions and cities from the UN OCHA administrative
-- boundaries (COD-AB), bundled as reference files: a region is chosen from
-- the country's official level-1 areas, and a city is built from one or more
-- official level-2 districts of its region (its boundary is their union and
-- its centre lies inside it). These columns keep the official codes
-- ("P-codes") so the same choices are shown again when the record is edited,
-- and so the same official region cannot be added twice to a country.
-- ============================================================================

alter table public.regions add column if not exists reference_code text;
alter table public.cities add column if not exists reference_codes text[] not null default '{}';

comment on column public.regions.reference_code is
  'Official P-code of the level-1 area this region was created from (UN OCHA COD-AB), e.g. TZ02.';
comment on column public.cities.reference_codes is
  'Official P-codes of the level-2 districts this city was built from (UN OCHA COD-AB), e.g. {TZ1902,TZ1903}.';

create unique index if not exists regions_country_reference_key
  on public.regions (country_id, reference_code)
  where reference_code is not null;
