-- ============================================================================
-- SafeShift — Migration 0195
-- Currencies and languages are managed in the console's Settings.
--
-- Both tables were read-only to staff (select policies only); they could be
-- filled only through the raw record editor. The console now has a
-- Currencies page (manage_countries, like Countries) and a Languages page
-- (manage_localization, like Localization strings). Rows are deactivated,
-- never deleted: countries, prices, payments and messages point at them.
-- ============================================================================

drop policy if exists currencies_insert_manage_countries on public.currencies;
create policy currencies_insert_manage_countries on public.currencies
  for insert to authenticated
  with check ((select public.has_permission('manage_countries')));

drop policy if exists currencies_update_manage_countries on public.currencies;
create policy currencies_update_manage_countries on public.currencies
  for update to authenticated
  using ((select public.has_permission('manage_countries')))
  with check ((select public.has_permission('manage_countries')));

drop policy if exists languages_insert_manage_localization on public.languages;
create policy languages_insert_manage_localization on public.languages
  for insert to authenticated
  with check ((select public.has_permission('manage_localization')));

drop policy if exists languages_update_manage_localization on public.languages;
create policy languages_update_manage_localization on public.languages
  for update to authenticated
  using ((select public.has_permission('manage_localization')))
  with check ((select public.has_permission('manage_localization')));

grant insert, update on public.currencies to authenticated;
grant insert, update on public.languages to authenticated;
