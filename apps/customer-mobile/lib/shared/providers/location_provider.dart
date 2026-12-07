import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../models/user_location.dart';
import '../services/location_service.dart';

final locationServiceProvider = Provider<LocationService>((ref) {
  ref.keepAlive();
  return const LocationService();
});

/// Current device location with permission/GPS recovery states.
///
/// A successful fix is cached for two minutes so opening the pickup sheet and
/// then the delivery sheet does not trigger two GPS requests. Call
/// [CurrentLocationNotifier.refresh] when the customer explicitly asks for a
/// fresh position.
final currentLocationProvider =
    NotifierProvider<CurrentLocationNotifier, LocationState>(
      CurrentLocationNotifier.new,
    );

class CurrentLocationNotifier extends Notifier<LocationState> {
  static const Duration _cacheTtl = Duration(minutes: 2);

  bool _permissionRequested = false;

  @override
  LocationState build() => const LocationState();

  Future<UserLocation?> ensureLocation({
    bool forceRefresh = false,
    bool requestPermission = true,
  }) async {
    final cached = state.location;
    if (!forceRefresh &&
        cached != null &&
        !cached.isStale &&
        DateTime.now().difference(cached.timestamp) < _cacheTtl) {
      return cached;
    }
    return _load(
      forceRefresh: forceRefresh,
      requestPermission: requestPermission,
    );
  }

  Future<UserLocation?> refresh() =>
      _load(forceRefresh: true, requestPermission: true);

  Future<UserLocation?> _load({
    required bool forceRefresh,
    required bool requestPermission,
  }) async {
    if (state.isLoading && !forceRefresh) return state.location;

    state = LocationState(
      status: LocationStatus.loading,
      location: state.location,
      isRefreshing: state.hasLocation,
    );

    final service = ref.read(locationServiceProvider);
    try {
      final enabled = await service.isServiceEnabled();
      if (!enabled) {
        state = LocationState(
          status: LocationStatus.serviceDisabled,
          message: tr(
            'Location services are off. Turn them on in device settings, or search for a place manually.',
            'Huduma za mahali zimezimwa. Ziwashe kwenye mipangilio ya simu, au tafuta mahali mwenyewe.',
          ),
        );
        return null;
      }

      var permission = await service.checkPermission();
      if (permission == LocationPermission.denied &&
          requestPermission &&
          !_permissionRequested) {
        _permissionRequested = true;
        permission = await service.requestPermission();
      }

      switch (permission) {
        case LocationPermission.denied:
          state = LocationState(
            status: LocationStatus.permissionDenied,
            message: tr(
              'Location permission is needed to show nearby places. You can still search manually.',
              'Ruhusa ya mahali inahitajika kuonyesha maeneo ya karibu. Bado unaweza kutafuta mwenyewe.',
            ),
          );
          return null;
        case LocationPermission.deniedForever:
          state = LocationState(
            status: LocationStatus.permissionDeniedForever,
            message: tr(
              'Location permission is off. Open app settings to enable it, or search for a place manually.',
              'Ruhusa ya mahali imezimwa. Fungua mipangilio ya programu kuiwasha, au tafuta mahali mwenyewe.',
            ),
          );
          return null;
        case LocationPermission.unableToDetermine:
          state = LocationState(
            status: LocationStatus.restricted,
            message: tr(
              'Location access is restricted on this device. You can still search manually.',
              'Ufikiaji wa mahali umezuiwa kwenye simu hii. Bado unaweza kutafuta mwenyewe.',
            ),
          );
          return null;
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }

      UserLocation? location;
      try {
        final position = await service.getCurrentPosition();
        location = service.toUserLocation(position);
      } on LocationFailure catch (failure) {
        // A timed-out GPS fix is not a dead end: fall back to the platform's
        // last known position and let the UI mark it as stale.
        if (failure.type == LocationFailureType.timeout ||
            failure.type == LocationFailureType.unavailable) {
          final lastKnown = await service.getLastKnownPosition();
          if (lastKnown != null) {
            location = service.toUserLocation(
              lastKnown,
              source: UserLocationSource.lastKnown,
            );
          }
        }
        if (location == null) {
          state = LocationState(
            status: _statusFor(failure.type),
            message: failure.message,
          );
          return null;
        }
      }

      state = LocationState(status: LocationStatus.ready, location: location);
      return location;
    } catch (_) {
      state = LocationState(
        status: LocationStatus.unavailable,
        message: tr(
          'Your location is unavailable right now. Try again or search for a place manually.',
          'Mahali ulipo hapatikani kwa sasa. Jaribu tena au tafuta mahali mwenyewe.',
        ),
      );
      return null;
    }
  }

  Future<bool> openAppSettings() =>
      ref.read(locationServiceProvider).openAppSettings();

  Future<bool> openLocationSettings() =>
      ref.read(locationServiceProvider).openLocationSettings();

  /// Clears the cached fix, for example after the app returns from settings.
  void reset() {
    _permissionRequested = false;
    state = const LocationState();
  }

  LocationStatus _statusFor(LocationFailureType type) {
    switch (type) {
      case LocationFailureType.permissionDenied:
        return LocationStatus.permissionDenied;
      case LocationFailureType.permissionDeniedForever:
        return LocationStatus.permissionDeniedForever;
      case LocationFailureType.restricted:
        return LocationStatus.restricted;
      case LocationFailureType.serviceDisabled:
        return LocationStatus.serviceDisabled;
      case LocationFailureType.timeout:
        return LocationStatus.timeout;
      case LocationFailureType.unavailable:
        return LocationStatus.unavailable;
    }
  }
}
