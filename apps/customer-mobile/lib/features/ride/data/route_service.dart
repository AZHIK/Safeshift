import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/supabase_client.dart';
import '../../../../core/network/supabase_init.dart';

/// Result of a road route computation returned by the `maps-route` edge
/// function (Google Routes API `Compute Routes`).
class RouteResult {
  const RouteResult({
    required this.distanceKm,
    required this.durationMin,
    required this.encodedPolyline,
    this.routeLabel,
    this.trafficAware = false,
  });

  final double distanceKm;
  final int durationMin;
  final String encodedPolyline;
  final String? routeLabel;
  final bool trafficAware;
}

/// Routing errors surfaced to the rider without exposing provider internals.
enum RouteErrorType {
  notConfigured,
  network,
  timeout,
  invalidRequest,
  notFound,
  rateLimited,
  noRoute,
  server,
  unknown,
}

class RouteException implements Exception {
  const RouteException(this.type, this.message, {this.statusCode});

  final RouteErrorType type;
  final String message;
  final int? statusCode;

  bool get isConfigurationError => type == RouteErrorType.notConfigured;
  bool get isRateLimited => type == RouteErrorType.rateLimited;
  bool get isNoRoute => type == RouteErrorType.noRoute;
  bool get isNetwork => type == RouteErrorType.network;

  @override
  String toString() => 'RouteException($type)';
}

/// Computes actual road routes between two points via the `maps-route` Supabase
/// Edge Function, which wraps Google Routes API `Compute Routes` server-side.
///
/// Provider credentials never reach the client: the function holds the Google
/// Maps API key in Supabase Vault and attaches the user's Supabase JWT itself.
class RouteService {
  RouteService({SupabaseClient? client})
    : _client = client ?? SupabaseInit.client;

  final SupabaseClient _client;

  /// Returns a [RouteResult] describing the driving route from [origin] to
  /// [destination]. Throws [RouteException] on failure.
  Future<RouteResult> computeRoute({
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
    List<({double lat, double lng})> waypoints = const [],
  }) async {
    if (!_isValidCoordinate(originLat, originLng)) {
      throw RouteException(
        RouteErrorType.invalidRequest,
        tr('Invalid pickup coordinates.', 'Viwianishi vya kuchukua si sahihi.'),
      );
    }
    if (!_isValidCoordinate(destinationLat, destinationLng)) {
      throw RouteException(
        RouteErrorType.invalidRequest,
        tr(
          'Invalid destination coordinates.',
          'Viwianishi vya unakoenda si sahihi.',
        ),
      );
    }

    final body = <String, dynamic>{
      'origin': {'lat': originLat, 'lng': originLng},
      'destination': {'lat': destinationLat, 'lng': destinationLng},
      'mode': 'driving',
      if (waypoints.isNotEmpty)
        'waypoints': [
          for (final point in waypoints) {'lat': point.lat, 'lng': point.lng},
        ],
    };

    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        ApiConfig.mapsRoute,
        body: body,
      );
    } on FunctionException catch (error) {
      throw mapRouteFunctionException(error);
    } on Exception {
      throw RouteException(
        RouteErrorType.network,
        tr(
          'You appear to be offline. Check your connection and try again.',
          'Inaonekana huna mtandao. Angalia muunganisho wako kisha ujaribu tena.',
        ),
      );
    }

    // `functions.invoke` wraps the decoded body in a `FunctionResponse`. The
    // Edge Function envelope ({ data, error }) lives in `.data`; the wrapper
    // itself is not a Map.
    final payload = response.data;
    if (payload is! Map) {
      throw RouteException(
        RouteErrorType.server,
        tr(
          'The routing service returned an invalid response.',
          'Huduma ya njia imerudisha jibu lisilo sahihi.',
        ),
      );
    }

    final error = payload['error'];
    if (error != null && error is Map) {
      final code = (error['code'] as String? ?? '').toLowerCase();
      if (code == 'provider_unavailable' || code == 'provider_error') {
        // The provider message ("google_maps rejected the request") and the
        // error details are for operators, not riders. Keep them out of the UI.
        _debugProviderError(error);
        throw RouteException(
          RouteErrorType.server,
          tr(
            'The routing service is unavailable right now. Please try again.',
            'Huduma ya njia haipatikani kwa sasa. Tafadhali jaribu tena.',
          ),
        );
      }
      if (code == 'rate_limited') {
        throw RouteException(
          RouteErrorType.rateLimited,
          tr(
            'Too many route requests. Please wait and try again.',
            'Maombi ya njia ni mengi. Tafadhali subiri kisha ujaribu tena.',
          ),
        );
      }
      if (code == 'validation_error') {
        throw RouteException(
          RouteErrorType.invalidRequest,
          tr(
            'Could not calculate a route for these locations.',
            'Imeshindikana kukokotoa njia kwa maeneo haya.',
          ),
        );
      }
      throw RouteException(
        RouteErrorType.server,
        tr(
          'The routing service could not complete that request.',
          'Huduma ya njia haikuweza kukamilisha ombi hilo.',
        ),
      );
    }

    final data = payload['data'];
    if (data == null || data is! Map) {
      throw RouteException(
        RouteErrorType.server,
        tr(
          'The routing service returned no route data.',
          'Huduma ya njia haikurudisha taarifa za njia.',
        ),
      );
    }

    final distanceKm = (data['distance_km'] as num?)?.toDouble();
    final durationMin = (data['duration_min'] as num?)?.toInt();
    final encodedPolyline = data['encoded_polyline'] as String?;

    if (distanceKm == null || distanceKm <= 0) {
      throw RouteException(
        RouteErrorType.noRoute,
        tr(
          'No driving route was found between these locations.',
          'Hakuna njia ya gari iliyopatikana kati ya maeneo haya.',
        ),
      );
    }
    if (durationMin == null || durationMin <= 0) {
      throw RouteException(
        RouteErrorType.noRoute,
        tr(
          'No driving route was found between these locations.',
          'Hakuna njia ya gari iliyopatikana kati ya maeneo haya.',
        ),
      );
    }
    if (encodedPolyline == null || encodedPolyline.isEmpty) {
      throw RouteException(
        RouteErrorType.noRoute,
        tr(
          'The route could not be resolved. Try a nearby location.',
          'Njia haikuweza kupatikana. Jaribu mahali karibu.',
        ),
      );
    }

    return RouteResult(
      distanceKm: distanceKm,
      durationMin: durationMin,
      encodedPolyline: encodedPolyline,
      routeLabel: data['route_label'] as String?,
      trafficAware: data['traffic_aware'] as bool? ?? false,
    );
  }

  bool _isValidCoordinate(double lat, double lng) =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;

  /// Prints the provider-side detail of a failed routing call.
  ///
  /// The Edge Function returns the actionable provider status and message in
  /// `error.details` (for example `INVALID_ARGUMENT` or `API_KEY_INVALID`).
  /// Riders never see it, but it is the only clue when the route silently
  /// fails to draw.
  void _debugProviderError(Map<Object?, Object?> error) {
    if (!kDebugMode) return;
    final details = error['details'];
    debugPrint(
      'SafeShift route provider error: '
      '${error['message']} ${details is Map ? details : ''}',
    );
  }

  /// Translates a failed Edge Function invocation into a rider-safe error.
  ///
  /// The HTTP status is the only signal available here. A 404 means the
  /// `maps-route` function is not deployed on the project, which is a
  /// deployment problem rather than a rider problem.
  @visibleForTesting
  static RouteException mapRouteFunctionException(FunctionException error) {
    final status = error.status;
    if (status == 401 || status == 403) {
      return RouteException(
        RouteErrorType.invalidRequest,
        tr(
          'Routing is not available. Check the Google Maps configuration.',
          'Huduma ya njia haipatikani. Angalia mipangilio ya Google Maps.',
        ),
      );
    }
    if (status == 404) {
      // The `maps-route` Edge Function is not deployed on this project.
      return RouteException(
        RouteErrorType.notConfigured,
        tr(
          'Routing is not available right now. Please try again shortly.',
          'Huduma ya njia haipatikani kwa sasa. Tafadhali jaribu tena baada ya muda mfupi.',
        ),
      );
    }
    if (status == 429) {
      return RouteException(
        RouteErrorType.rateLimited,
        tr(
          'Too many route requests. Please wait and try again.',
          'Maombi ya njia ni mengi. Tafadhali subiri kisha ujaribu tena.',
        ),
        statusCode: 429,
      );
    }
    if (status == 502) {
      return RouteException(
        RouteErrorType.server,
        tr(
          'The routing service is unavailable right now. Please try again.',
          'Huduma ya njia haipatikani kwa sasa. Tafadhali jaribu tena.',
        ),
      );
    }
    if (status >= 500) {
      return RouteException(
        RouteErrorType.server,
        tr(
          'The routing service is unavailable right now. Please try again.',
          'Huduma ya njia haipatikani kwa sasa. Tafadhali jaribu tena.',
        ),
      );
    }
    return RouteException(
      RouteErrorType.unknown,
      tr(
        'Something went wrong while calculating the route. Please try again.',
        'Hitilafu imetokea wakati wa kukokotoa njia. Tafadhali jaribu tena.',
      ),
    );
  }
}

/// Provides a shared, keep-alive route service instance.
///
/// The Supabase client comes from [supabaseProvider] rather than the
/// `SupabaseInit` global, so the routing flow follows the same rule as every
/// other feature and stays testable.
final routeServiceProvider = Provider<RouteService>((ref) {
  ref.keepAlive();
  return RouteService(client: ref.watch(supabaseProvider));
});
