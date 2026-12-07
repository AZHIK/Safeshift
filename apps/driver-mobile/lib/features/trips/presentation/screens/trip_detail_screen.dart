import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/cards/status_pill.dart';
import '../../../../core/widgets/feedback/app_empty_state.dart';
import '../../../home/domain/entities/driver_job.dart';
import '../../../home/presentation/widgets/customer_rating_card.dart';
import '../../../wallet/wallet_screen.dart';
import '../../providers/trips_provider.dart';

String _tzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

/// Pushed route: details of a real trip owned by the signed-in driver.
///
/// The trip is loaded by id from the server instead of filtering the history
/// page, so routes to older trips resolve and unknown/foreign ids show a
/// missing state rather than a stale list entry.
class TripDetailScreen extends ConsumerWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(driverTripDetailProvider(tripId));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Trip details', 'Maelezo ya safari'))),
      body: trip.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => AppEmptyState(
          icon: Icons.cloud_off_rounded,
          title: tr(
            'Could not load this trip',
            'Imeshindikana kupakia safari hii',
          ),
          message: ErrorHandler.map(error, stackTrace: stack).message,
          actionLabel: tr('Try again', 'Jaribu tena'),
          onAction: () => ref.invalidate(driverTripDetailProvider(tripId)),
        ),
        data: (trip) {
          if (trip == null) {
            return AppEmptyState(
              icon: Icons.search_off_rounded,
              title: tr('Trip not found', 'Safari haikupatikana'),
              message: tr(
                'This trip does not exist or does not belong to your account.',
                'Safari hii haipo au si ya akaunti yako.',
              ),
              actionLabel: tr('Back to trips', 'Rudi kwenye safari'),
              onAction: () =>
                  context.canPop() ? context.pop() : context.go('/trips'),
            );
          }
          return _TripDetails(trip: trip);
        },
      ),
    );
  }
}

class _TripDetails extends StatelessWidget {
  const _TripDetails({required this.trip});

  final DriverJob trip;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSizes.lg),
      children: [
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StatusPill(status: trip.status ?? 'completed'),
                  const Spacer(),
                  Text(
                    trip.completedAt == null
                        ? tr(
                            'Completion time unavailable',
                            'Muda wa kukamilika haupatikani',
                          )
                        : DateFormat('d MMM yyyy, h:mm a')
                              .format(trip.completedAt!),
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSizes.md),
              _Leg(
                icon: Icons.location_on_rounded,
                color: context.colors.secondary,
                label: tr('Pickup', 'Kuchukua'),
                value: trip.pickup,
              ),
              const SizedBox(height: AppSizes.sm),
              _Leg(
                icon: Icons.flag_rounded,
                color: context.colors.error,
                label: tr('Destination', 'Unakoenda'),
                value: trip.destination,
              ),
              const Divider(height: AppSizes.lg),
              _Row(
                label: tr('Distance', 'Umbali'),
                value: '${trip.distanceKm.toStringAsFixed(1)} km',
              ),
              _Row(label: tr('Customer', 'Mteja'), value: trip.customerName),
              _Row(label: tr('Cargo', 'Mzigo'), value: trip.cargoClass),
              if (trip.cargoDescription != null &&
                  trip.cargoDescription!.isNotEmpty)
                _Row(
                  label: tr('Description', 'Maelezo'),
                  value: trip.cargoDescription!,
                ),
              if (trip.cargoWeightKg != null)
                _Row(
                  label: tr('Weight', 'Uzito'),
                  value: '${trip.cargoWeightKg} kg',
                ),
              _Row(
                label: tr('Fare', 'Nauli'),
                value: _tzs(trip.estimatedFareTzs),
                isTotal: true,
              ),
            ],
          ),
        ),
        // Rate the customer, or change the rating, for 7 days after delivery.
        if (trip.status == 'completed' || trip.status == 'delivered') ...[
          CashPaymentCard(jobId: trip.id),
          const SizedBox(height: AppSizes.md),
          CustomerRatingCard(jobId: trip.id, customerName: trip.customerName),
        ],
      ],
    );
  }
}

class _Leg extends StatelessWidget {
  const _Leg({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: AppSizes.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              Text(value, style: TextStyles.title),
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.isTotal = false});

  final String label;
  final String value;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyles.caption.copyWith(
                color: context.colors.onSurfaceVariant,
                fontSize: isTotal ? 14 : 12,
              ),
            ),
          ),
          Text(
            value,
            style: isTotal
                ? TextStyles.title.copyWith(fontSize: 15)
                : const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
