import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../domain/driver_application.dart';

/// Where the driver's application stands.
class DriverApplicationState {
  const DriverApplicationState({
    required this.canEdit,
    this.awaitingReview = false,
    this.rejectionReason,
  });

  /// The driver can still change their details.
  final bool canEdit;

  /// A request is waiting for staff, also when sent again after a rejection.
  final bool awaitingReview;

  /// What staff wrote when they last rejected the driver.
  final String? rejectionReason;
}

final driverApplicationProvider =
    FutureProvider.autoDispose<DriverApplicationState>((ref) async {
      final (uid, status) = ref.watch(
        authProvider.select(
          (auth) => (auth.currentUser?.id, auth.driverVerificationStatus),
        ),
      );
      if (uid == null || !isEditableStatus(status)) {
        return const DriverApplicationState(canEdit: false);
      }
      final client = ref.watch(supabaseProvider);
      final (fleets, requests) = await (
        client
            .from('fleet_members')
            .select('id')
            .eq('driver_id', uid)
            .eq('is_active', true)
            .limit(1),
        client
            .from('verification_requests')
            .select('status, decision_notes')
            .eq('driver_id', uid)
            .order('submitted_at', ascending: false)
            .limit(1),
      ).wait;
      final latest = requests.firstOrNull;
      return DriverApplicationState(
        canEdit: canEditApplication(
          verificationStatus: status,
          inFleet: fleets.isNotEmpty,
        ),
        awaitingReview: const {
          'pending',
          'in_review',
        }.contains(latest?['status']),
        rejectionReason: latest?['status'] == 'rejected'
            ? latest!['decision_notes'] as String?
            : null,
      );
    });
