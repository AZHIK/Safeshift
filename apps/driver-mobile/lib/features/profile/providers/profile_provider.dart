import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../core/network/supabase_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../domain/entities/driver_profile.dart';

/// Real driver profile loaded from `profiles` (via AuthService) and `drivers`.
///
/// Returns null when the authenticated profile has no drivers row. The router
/// sends that case to /driver-onboarding instead of /home.
final driverProfileStateProvider =
    AsyncNotifierProvider<DriverProfileNotifier, DriverProfile?>(
      DriverProfileNotifier.new,
    );

class DriverProfileNotifier extends AsyncNotifier<DriverProfile?> {
  @override
  Future<DriverProfile?> build() async {
    final auth = ref.watch(authProvider);
    final user = auth.currentUser;
    if (!auth.isAuthenticated || user == null) return null;

    final client = ref.watch(supabaseProvider);
    final row = await client
        .from('drivers')
        .select(
          'id, rating, total_trips, verification_status, home_city_id, '
          'current_vehicle_id',
        )
        .eq('id', user.id)
        .maybeSingle();

    if (row == null) return null;

    // The vehicle category is a catalogue row, not a fixed label: read the
    // name and the icon of the vehicle type the driver actually operates.
    final (vehicle, account) = await (
      _currentVehicleType(client, row['current_vehicle_id'] as String?),
      client
          .from('profiles')
          .select(
            'phone, email, phone_verified, email_verified, terms_accepted_at, privacy_accepted_at, '
            'last_login_at',
          )
          .eq('id', user.id)
          .maybeSingle(),
    ).wait;
    String? text(String key) {
      final value = (account?[key] as String?)?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    DateTime? time(String key) =>
        DateTime.tryParse(account?[key] as String? ?? '');
    // Only the number on the profile: a confirmed sign-in number is copied
    // there by the server (migration 0202), nothing is guessed here.
    final phone = text('phone') ?? '';

    final email = text('email') ?? user.email;
    // A Google email is confirmed by the sign-in itself.
    final signIn = client.auth.currentUser;
    final signInEmailConfirmed =
        signIn?.emailConfirmedAt != null &&
        signIn?.email?.toLowerCase() == email.toLowerCase();

    return DriverProfile(
      id: user.id,
      fullName: user.fullName.isEmpty
          ? tr('SafeShift driver', 'Dereva wa SafeShift')
          : user.fullName,
      phone: phone,
      email: email,
      phoneVerified: account?['phone_verified'] == true,
      emailVerified: account?['email_verified'] == true || signInEmailConfirmed,
      rating: (row['rating'] as num?)?.toDouble() ?? 0,
      completedTrips: (row['total_trips'] as num?)?.toInt() ?? 0,
      verified: row['verification_status'] == 'verified',
      vehicleTypeId: vehicle?.id,
      vehicleClass: vehicle?.name ?? '',
      vehicleIconUrl: vehicle?.iconUrl,
      zone: 'Tanzania',
      termsAcceptedAt: time('terms_accepted_at'),
      privacyAcceptedAt: time('privacy_accepted_at'),
      lastLoginAt: time('last_login_at'),
    );
  }

  /// The `public.vehicle_types` row behind the driver's current vehicle.
  Future<_VehicleTypeRow?> _currentVehicleType(
    SupabaseClient client,
    String? vehicleId,
  ) async {
    if (vehicleId == null) return null;
    final row = await client
        .from('vehicles')
        .select('vehicle_types(id, name, icon_url)')
        .eq('id', vehicleId)
        .maybeSingle();
    final types = row?['vehicle_types'];
    if (types is! Map) return null;
    return _VehicleTypeRow(
      id: types['id'] as String? ?? '',
      name: types['name'] as String? ?? '',
      iconUrl: types['icon_url'] as String?,
    );
  }

  /// Refreshes the profile after onboarding or verification changes.
  Future<void> refreshProfile() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }

  void clearProfile() {
    state = const AsyncData(null);
  }
}

class _VehicleTypeRow {
  const _VehicleTypeRow({
    required this.id,
    required this.name,
    required this.iconUrl,
  });

  final String id;
  final String name;
  final String? iconUrl;
}
