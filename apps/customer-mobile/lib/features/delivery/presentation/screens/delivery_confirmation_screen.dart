import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/cards/receipt_card.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../core/widgets/feedback/rating_dialog.dart';
import '../../../../core/widgets/inputs/otp_boxes.dart';
import '../../../ride/providers/ride_provider.dart';
import '../../providers/delivery_provider.dart';

class DeliveryConfirmationScreen extends ConsumerStatefulWidget {
  const DeliveryConfirmationScreen({super.key});

  @override
  ConsumerState<DeliveryConfirmationScreen> createState() =>
      _DeliveryConfirmationScreenState();
}

class _DeliveryConfirmationScreenState
    extends ConsumerState<DeliveryConfirmationScreen> {
  late final TextEditingController _codeController = TextEditingController();
  String _code = '';

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _rateDriver(String driverName) async {
    await showDialog<void>(
      context: context,
      builder: (_) => RatingDialog(
        driverName: driverName,
        onRatingSubmitted: (rating) => AppSnackbar.showSuccess(
          context,
          tr(
            'Thanks for rating $driverName $rating stars.',
            'Asante kwa kumpa $driverName nyota $rating.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final delivery = ref.watch(deliveryProvider);
    final ride = ref.watch(rideProvider);
    final isReceipt = delivery.phase == DeliveryPhase.receipt;
    final driverName =
        ride.driver?.name ?? tr('SafeShift driver', 'Dereva wa SafeShift');
    final pickup =
        ride.pickupAddress ?? ride.pickup?.name ?? tr('Pickup', 'Kuchukua');
    final destination =
        ride.destinationAddress ??
        ride.destination?.name ??
        tr('Destination', 'Unakoenda');
    final total = (ride.quoteTotal ?? 0).toDouble();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Confirm Delivery', 'Thibitisha Kufikishwa')),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSizes.lg,
            AppSizes.lg,
            AppSizes.lg,
            AppSizes.xl,
          ),
          children: isReceipt
              ? <Widget>[
                  Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.45, end: 1),
                      duration: const Duration(milliseconds: 550),
                      curve: Curves.elasticOut,
                      builder: (context, scale, child) =>
                          Transform.scale(scale: scale, child: child),
                      child: Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          color: context.colors.secondaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 48,
                          color: context.colors.secondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSizes.md),
                  Text(
                    tr('Delivery Confirmed', 'Kufikishwa Kumethibitishwa'),
                    textAlign: TextAlign.center,
                    style: TextStyles.headline.copyWith(fontSize: 21),
                  ),
                  const SizedBox(height: AppSizes.lg),
                  ReceiptCard(
                    jobId: ride.jobId ?? '—',
                    date: DateTime.now(),
                    driverName: driverName,
                    pickup: pickup,
                    destination: destination,
                    total: total,
                    paymentMethod: ride.paymentMethod.name,
                  ),
                ]
              : <Widget>[
                  const SizedBox(height: AppSizes.lg),
                  Center(
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: context.colors.secondaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 48,
                        color: context.colors.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSizes.lg),
                  Text(
                    tr('Your delivery has arrived', 'Mzigo wako umefika'),
                    textAlign: TextAlign.center,
                    style: TextStyles.headline.copyWith(fontSize: 21),
                  ),
                  const SizedBox(height: AppSizes.xs),
                  Text(
                    tr(
                      'Please confirm to complete the job',
                      'Tafadhali thibitisha ili kukamilisha kazi',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyles.body.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSizes.xl),
                  InfoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('Delivery code', 'Msimbo wa kufikisha'),
                          style: TextStyles.title,
                        ),
                        const SizedBox(height: AppSizes.xs),
                        Text(
                          tr(
                            'Enter the 6-digit code shown by the driver',
                            'Weka msimbo wa tarakimu 6 alioonyesha dereva',
                          ),
                          style: TextStyles.body.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSizes.lg),
                        OtpBoxes(
                          controller: _codeController,
                          length: 6,
                          onChanged: (value) => setState(() => _code = value),
                          onCompleted: (value) => setState(() => _code = value),
                        ),
                      ],
                    ),
                  ),
                ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSizes.lg,
            AppSizes.sm,
            AppSizes.lg,
            AppSizes.md,
          ),
          child: isReceipt
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PrimaryButton(
                      label: tr('Rate Driver', 'Mpe Dereva Tathmini'),
                      onPressed: () => _rateDriver(driverName),
                    ),
                    TextButton(
                      onPressed: () => context.go('/home'),
                      child: Text(tr('Back to Home', 'Rudi Mwanzo')),
                    ),
                  ],
                )
              : PrimaryButton(
                  label: delivery.isLoading
                      ? tr('Confirming…', 'Inathibitisha…')
                      : tr('Confirm Delivery', 'Thibitisha Kufikishwa'),
                  isLoading: delivery.isLoading,
                  onPressed: _code.length == 6 && !delivery.isLoading
                      ? () => ref
                            .read(deliveryProvider.notifier)
                            .confirmDelivery()
                      : null,
                ),
        ),
      ),
    );
  }
}
