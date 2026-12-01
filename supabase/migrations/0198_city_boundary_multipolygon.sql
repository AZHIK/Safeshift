-- ============================================================================
-- SafeShift — Migration 0198
-- A city's boundary may be several pieces.
--
-- Cities are built from official districts (migration 0197); joined
-- together they are often several pieces — islands such as Ukerewe, or
-- districts that do not touch. The boundary column accepted one polygon
-- only. It now accepts a polygon or a multipolygon (nothing else), which
-- every booking check (ST_Covers) already handles.
-- ============================================================================

alter table public.cities
  alter column boundary type extensions.geography(Geometry, 4326)
  using boundary::extensions.geography(Geometry, 4326);

alter table public.cities drop constraint if exists cities_boundary_shape_check;
alter table public.cities add constraint cities_boundary_shape_check check (
  boundary is null
  or extensions.ST_GeometryType(boundary::extensions.geometry) in ('ST_Polygon', 'ST_MultiPolygon')
);

comment on column public.cities.boundary is
  'Where the city operates: a polygon or multipolygon (several pieces, e.g. islands). Bookings must start and end inside an active city''s boundary.';
