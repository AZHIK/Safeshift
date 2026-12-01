// @terraformer/wkt ships no type declarations; these are the two functions it exports.
declare module '@terraformer/wkt' {
  export function geojsonToWKT(geometry: import('geojson').Geometry): string;
  export function wktToGeoJSON(wkt: string): import('geojson').Geometry;
}
