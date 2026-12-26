-- ============================================================================
-- SafeShift — Migration 0213
-- The document types the driver app collects, and recovery of uploads that
-- were saved without a record.
--
-- document_types was only filled by the development seeds, so a project set
-- up without them had none. The driver app then uploaded the files but had no
-- type to record them under, and staff saw "No driver documents uploaded".
--
--   1. The four types the app collects always exist. Existing rows are kept.
--   2. Each uploaded application file (<owner id>/<timestamp>_<code>.<ext>)
--      with no document of that type gets its record, as pending. National ID
--      and insurance policy numbers were never stored, so staff read those
--      from the photo.
-- ============================================================================

-- Same ids as the development seeds.
insert into public.document_types (id, country_id, code, name, description, applies_to, is_required, has_expiry, validity_days) values
  ('20000000-0000-4000-8000-000000000001', null, 'driving_licence', 'Driving licence', 'Valid transport driving licence.', 'driver', true, true, 3650),
  ('20000000-0000-4000-8000-000000000002', null, 'national_id', 'National ID', 'Government-issued national identity document.', 'driver', true, true, 3650),
  ('20000000-0000-4000-8000-000000000004', null, 'vehicle_registration', 'Vehicle registration', 'Vehicle registration certificate.', 'vehicle', true, true, 365),
  ('20000000-0000-4000-8000-000000000005', null, 'insurance_certificate', 'Insurance certificate', 'Current vehicle insurance cover.', 'vehicle', true, true, 365)
on conflict do nothing;

insert into public.driver_documents (
  driver_id, document_type_id, document_number, expires_at, file_path,
  file_mime_type, file_size_bytes, verification_status, created_at)
select distinct on (d.id, t.id)
       d.id, t.id,
       case when t.code = 'driving_licence' then d.licence_number end,
       case when t.code = 'driving_licence' then d.licence_expiry end,
       o.name, o.metadata ->> 'mimetype', (o.metadata ->> 'size')::bigint, 'pending', o.created_at
  from storage.objects o
  join public.drivers d on d.id::text = split_part(o.name, '/', 1)
  join public.document_types t
    on t.country_id is null
   and t.code in ('national_id', 'driving_licence')
   and split_part(o.name, '/', 2) ~ ('^[0-9]+_' || t.code || '\.[A-Za-z0-9]+$')
 where o.bucket_id = 'driver-documents'
   and not exists (
     select 1 from public.driver_documents x
       join public.document_types xt on xt.id = x.document_type_id
      where x.driver_id = d.id and xt.code = t.code)
 order by d.id, t.id, o.created_at desc;

insert into public.vehicle_documents (
  vehicle_id, document_type_id, document_number, file_path,
  file_mime_type, file_size_bytes, verification_status, created_at)
select distinct on (v.id, t.id)
       v.id, t.id,
       case when t.code = 'vehicle_registration' then v.registration_number end,
       o.name, o.metadata ->> 'mimetype', (o.metadata ->> 'size')::bigint, 'pending', o.created_at
  from storage.objects o
  join public.vehicles v on v.id::text = split_part(o.name, '/', 1)
  join public.document_types t
    on t.country_id is null
   and t.code in ('vehicle_registration', 'insurance_certificate')
   and split_part(o.name, '/', 2) ~ ('^[0-9]+_' || t.code || '\.[A-Za-z0-9]+$')
 where o.bucket_id = 'vehicle-documents'
   and not exists (
     select 1 from public.vehicle_documents x
       join public.document_types xt on xt.id = x.document_type_id
      where x.vehicle_id = v.id and xt.code = t.code)
 order by v.id, t.id, o.created_at desc;
