import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/service_booking.dart';

/// The service the customer picked on the home sheet for the booking being
/// built. `null` means a plain booking (sent as `general`).
///
/// The ride flow reads it when it asks for a quote and clears it when the
/// draft is discarded or the move ends.
class ServiceBookingNotifier extends Notifier<ServiceBooking?> {
  @override
  ServiceBooking? build() => null;

  void select(ServiceBooking booking) => state = booking;

  /// Sets one detail; null or blank removes it.
  void setDetail(String key, Object? value) {
    final current = state;
    if (current != null) state = current.withDetail(key, value);
  }

  void clear() => state = null;
}

final serviceBookingProvider =
    NotifierProvider<ServiceBookingNotifier, ServiceBooking?>(
      ServiceBookingNotifier.new,
    );
