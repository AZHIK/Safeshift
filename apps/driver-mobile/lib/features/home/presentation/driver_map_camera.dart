import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart'
    show
        GeoPoint,
        bearingDegrees,
        distanceMeters,
        metersPerPixel,
        navigationZoom,
        offsetPoint;

/// Street-level camera for the driver's current leg.
CameraPosition driverNavigationCamera({
  required LatLng driver,
  required double visibleHeightPx,
  double? heading,
  double? speedKmh,
  List<LatLng> remainingRoute = const [],
}) {
  final position = (lat: driver.latitude, lng: driver.longitude);
  final zoom = navigationZoom(speedKmh) + 2.5;
  final bearing = heading ?? _routeBearing(position, remainingRoute);
  // Size the look-ahead at the displayed zoom so the car stays above the sheet.
  final metresAhead =
      visibleHeightPx * 0.22 * metersPerPixel(position.lat, zoom);
  final target = bearing != null && metresAhead > 0
      ? offsetPoint(position, bearing, metresAhead)
      : position;
  return CameraPosition(
    target: LatLng(target.lat, target.lng),
    zoom: zoom,
    bearing: bearing ?? 0,
    tilt: 45,
  );
}

double? _routeBearing(GeoPoint driver, List<LatLng> remainingRoute) {
  // The first point is the driver. Nearby duplicate vertices give noisy bearings.
  for (final point in remainingRoute.skip(1)) {
    final next = (lat: point.latitude, lng: point.longitude);
    if (distanceMeters(driver, next) >= 5) return bearingDegrees(driver, next);
  }
  return null;
}
