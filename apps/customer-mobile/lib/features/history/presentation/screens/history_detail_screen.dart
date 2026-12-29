import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/driver_avatar_card.dart';
import '../../../../core/widgets/cards/receipt_card.dart';
import '../../../booking/domain/entities/job.dart';
import '../../../payments/presentation/job_payment_card.dart';
import '../../../ride/data/ride_repository.dart';
import '../../../ride/presentation/widgets/move_rating_card.dart';
import '../../../ride/providers/ride_provider.dart';
import '../../../tracking/domain/entities/driver.dart';
import '../../providers/history_provider.dart';

class HistoryDetailScreen extends ConsumerWidget {
  const HistoryDetailScreen({super.key, required this.jobId});
  final String jobId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncJob = ref.watch(historyDetailProvider(jobId));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Trip Details', 'Maelezo ya Safari'))),
      body: asyncJob.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) {
          final failure = ErrorHandler.map(error, stackTrace: stack);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSizes.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(failure.message, textAlign: TextAlign.center),
                  const SizedBox(height: AppSizes.md),
                  PrimaryButton(
                    label: tr('Try again', 'Jaribu tena'),
                    onPressed: () =>
                        ref.invalidate(historyDetailProvider(jobId)),
                  ),
                ],
              ),
            ),
          );
        },
        data: (snapshot) {
          if (snapshot == null) {
            return Center(
              child: Text(tr('Trip not found.', 'Safari haikupatikana.')),
            );
          }
          final job = _jobFrom(snapshot);
          final driver = _driverFrom(snapshot);
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSizes.lg,
              AppSizes.md,
              AppSizes.lg,
              AppSizes.xl,
            ),
            children: <Widget>[
              Text(
                DateFormat('EEEE, d MMMM yyyy').format(
                  snapshot.completedAt ?? snapshot.createdAt ?? DateTime.now(),
                ),
                style: TextStyles.title.copyWith(fontSize: 16),
              ),
              const SizedBox(height: AppSizes.md),
              DriverAvatarCard(driver: driver),
              const SizedBox(height: AppSizes.md),
              _RouteSummary(job: job),
              const SizedBox(height: AppSizes.md),
              ReceiptCard.fromJob(job: job, driverName: driver.name),
              if (snapshot.isDelivered) ...[
                const SizedBox(height: AppSizes.md),
                JobPaymentCard(
                  jobId: snapshot.id,
                  isCash: snapshot.paymentMethod == 'cash',
                ),
              ],
              // Rate (or change a rating) for up to 7 days after delivery.
              if (snapshot.isDelivered && snapshot.driverName != null) ...[
                const SizedBox(height: AppSizes.md),
                MoveRatingCard(
                  jobId: snapshot.id,
                  driverName: snapshot.driverName,
                ),
              ],
            ],
          );
        },
      ),
      bottomNavigationBar: asyncJob.value == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSizes.lg,
                  AppSizes.sm,
                  AppSizes.lg,
                  AppSizes.md,
                ),
                child: PrimaryButton(
                  label: snapshotIsActive(asyncJob.value!)
                      ? tr('View trip', 'Tazama safari')
                      : tr('Start new move', 'Anza safari mpya'),
                  onPressed: () {
                    final snapshot = asyncJob.value!;
                    if (snapshotIsActive(snapshot)) {
                      ref.read(rideProvider.notifier).loadJob(snapshot.id);
                      context.go('/home');
                      return;
                    }
                    ref.read(rideProvider.notifier).reset();
                    context.go('/home');
                  },
                ),
              ),
            ),
    );
  }

  static bool snapshotIsActive(CustomerJobSnapshot snapshot) =>
      !snapshot.isTerminal;

  Job _jobFrom(CustomerJobSnapshot snapshot) => Job(
    id: snapshot.id,
    status: snapshot.status,
    pickupAddress: snapshot.pickupAddress,
    destinationAddress: snapshot.destinationAddress,
    quoteAmount: snapshot.amount,
    createdAt: snapshot.createdAt,
    driverId: snapshot.driverId,
    vehicleClassId: snapshot.vehicleType,
    vehicleClassIconUrl: snapshot.vehicleTypeIconUrl,
    paymentMethod: snapshot.paymentMethod,
  );

  Driver _driverFrom(CustomerJobSnapshot snapshot) => Driver(
    id: snapshot.driverId ?? '',
    name: snapshot.driverName ?? tr('SafeShift driver', 'Dereva wa SafeShift'),
    vehicleClass: snapshot.vehicleType ?? tr('Vehicle', 'Gari'),
    rating: snapshot.driverRating,
    phone: snapshot.driverPhone ?? '',
    completedTrips: 0,
    verified: snapshot.driverVerified,
  );
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({required this.job});
  final Job job;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tr('Route', 'Njia'), style: TextStyles.title),
          const SizedBox(height: AppSizes.md),
          _RouteRow(
            icon: Icons.trip_origin_rounded,
            color: context.colors.secondary,
            text: job.pickupAddress,
          ),
          const SizedBox(height: AppSizes.sm),
          _RouteRow(
            icon: Icons.location_on_rounded,
            color: context.colors.error,
            text: job.destinationAddress,
          ),
          const Divider(height: AppSizes.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(tr('Trip amount', 'Kiasi cha safari')),
              Text(
                'TZS ${NumberFormat('#,##0').format(job.quoteAmount)}',
                style: TextStyles.title,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.icon,
    required this.color,
    required this.text,
  });
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Icon(icon, size: 20, color: color),
      const SizedBox(width: AppSizes.sm),
      Expanded(
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ],
  );
}
