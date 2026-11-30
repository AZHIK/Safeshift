import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:safeshift_driver/features/home/presentation/driver_map_camera.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

void main() {
  const driver = LatLng(-6.79, 39.25);
  const position = (lat: -6.79, lng: 39.25);

  test('starts at street level and widens with driving speed', () {
    final zooms = [
      for (final speed in <double?>[null, 0, 30, 60, 90])
        driverNavigationCamera(
          driver: driver,
          visibleHeightPx: 400,
          speedKmh: speed,
        ).zoom,
    ];
    expect(zooms, [18.0, 18.0, 17.5, 17.0, 16.5]);
  });

  test('sizes the look-ahead at the displayed zoom above the sheet', () {
    for (final height in [240.0, 480.0]) {
      for (final speed in [10.0, 90.0]) {
        final camera = driverNavigationCamera(
          driver: driver,
          visibleHeightPx: height,
          heading: 90,
          speedKmh: speed,
          remainingRoute: const [driver, LatLng(-6.80, 39.25)],
        );
        final target = (
          lat: camera.target.latitude,
          lng: camera.target.longitude,
        );
        final aheadPx =
            distanceMeters(position, target) /
            metersPerPixel(driver.latitude, camera.zoom);
        expect(camera.bearing, 90);
        expect(bearingDegrees(position, target), closeTo(90, 0.01));
        expect(aheadPx, closeTo(height * 0.22, 0.1));
      }
    }
  });

  test('faces the upcoming road when GPS has no heading yet', () {
    final waiting = driverNavigationCamera(
      driver: driver,
      visibleHeightPx: 400,
    );
    expect(waiting.target, driver);
    final onRoute = driverNavigationCamera(
      driver: driver,
      visibleHeightPx: 400,
      remainingRoute: const [
        driver,
        LatLng(-6.789999, 39.25),
        LatLng(-6.79, 39.249),
      ],
    );
    expect(onRoute.bearing, closeTo(270, 0.01));
    expect(onRoute.target.longitude, lessThan(driver.longitude));
  });
}
