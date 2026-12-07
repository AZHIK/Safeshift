import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../models/user_location.dart';

/// Typed location failures so the UI can offer the right recovery action.
enum LocationFailureType {
  permissionDenied,
  permissionDeniedForever,
  restricted,
  serviceDisabled,
  timeout,
  unavailable,
}

class LocationFailure implements Exception {
  const LocationFailure(this.type, this.message);

  final LocationFailureType type;

  /// User-safe message. Never contains raw platform or provider details.
  final String message;

  @override
  String toString() => 'LocationFailure($type)';
}

/// Thin wrapper around `geolocator`.
///
/// Keeping platform calls here makes the permission/GPS logic reusable and
/// testable, and prevents screens from calling the plugin directly.
class LocationService {
  const LocationService();

  Future<bool> isServiceEnabled() => Geolocator.isLocationServiceEnabled();

  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();

  /// Returns the platform's last known fix, if one is available.
  ///
  /// This is used only as a fallback when a fresh GPS fix times out. It is
  /// never silently selected as the customer's pickup/delivery point.
  Future<Position?> getLastKnownPosition() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  Future<Position> getCurrentPosition({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );
    } on TimeoutException {
      throw LocationFailure(
        LocationFailureType.timeout,
        tr(
          'Getting your location timed out. You can try again or search manually.',
          'Kupata mahali ulipo kumechukua muda mrefu. Jaribu tena au tafuta mwenyewe.',
        ),
      );
    } on LocationServiceDisabledException {
      throw LocationFailure(
        LocationFailureType.serviceDisabled,
        tr(
          'Location services are turned off. Turn them on to use your current location.',
          'Huduma za mahali zimezimwa. Ziwashe ili kutumia mahali ulipo sasa.',
        ),
      );
    } on PermissionDeniedException {
      throw LocationFailure(
        LocationFailureType.permissionDenied,
        tr(
          'Location permission was denied. You can still search for a place.',
          'Ruhusa ya mahali imekataliwa. Bado unaweza kutafuta mahali.',
        ),
      );
    } catch (_) {
      throw LocationFailure(
        LocationFailureType.unavailable,
        tr(
          'Your location is unavailable right now. Try again or search manually.',
          'Mahali ulipo hapatikani kwa sasa. Jaribu tena au tafuta mwenyewe.',
        ),
      );
    }
  }

  UserLocation toUserLocation(
    Position position, {
    UserLocationSource source = UserLocationSource.gps,
  }) {
    return UserLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      timestamp: position.timestamp,
      source: source,
      isMocked: position.isMocked,
    );
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
