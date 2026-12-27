import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/config/mock_mode.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../../../core/widgets/buttons/primary_button.dart';
import '../../../../../core/widgets/cards/info_card.dart';
import '../../../domain/entities/driver_status.dart';
import '../../../providers/home_provider.dart';
import '../../../providers/job_recipient_provider.dart';
import 'service_details.dart';
import 'sheet_handle.dart';

/// Arrived-at-destination confirmation sheet.
///
/// In real mode the driver must enter the 6-digit code shown in the customer
/// app. Verification happens server-side; the trip is only completed after a
/// successful check.
class ArrivedAtDestinationSheet extends ConsumerStatefulWidget {
  const ArrivedAtDestinationSheet({super.key});

  @override
  ConsumerState<ArrivedAtDestinationSheet> createState() =>
      _ArrivedAtDestinationSheetState();
}

class _ArrivedAtDestinationSheetState
    extends ConsumerState<ArrivedAtDestinationSheet> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeProvider);
    final job = home.activeJob;
    if (job == null) return const SizedBox.shrink();
    final mock = ref.watch(mockEnabledProvider);
    final recipient = mock
        ? null
        : ref.watch(jobRecipientProvider(job.id)).value;

    return ListView(
      shrinkWrap: true,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSizes.lg,
        AppSizes.sm,
        AppSizes.lg,
        AppSizes.lg,
      ),
      children: [
        const SheetHandle(),
        Text(
          home.driverStatus == DriverStatus.delivered
              ? tr('Delivery confirmed', 'Kufikishwa kumethibitishwa')
              : tr('Arrived at destination', 'Umefika unakoenda'),
          style: TextStyles.headline.copyWith(fontSize: 18),
        ),
        const SizedBox(height: AppSizes.sm),
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(job.destination, style: TextStyles.title),
              const SizedBox(height: AppSizes.xs),
              Text(
                home.driverStatus == DriverStatus.delivered
                    ? tr(
                        'The customer has confirmed delivery. Complete the trip to finish the job.',
                        'Mteja amethibitisha kupokea. Kamilisha safari kumaliza kazi.',
                      )
                    : mock
                    ? tr(
                        'Confirm handover with the customer, then complete the trip.',
                        'Thibitisha makabidhiano na mteja, kisha kamilisha safari.',
                      )
                    : recipient != null
                    ? tr(
                        'Hand the goods to ${recipient.name} (${recipient.phone}) and ask them for the 6-digit delivery code we sent them by SMS.',
                        'Mkabidhi ${recipient.name} (${recipient.phone}) mizigo na umuombe msimbo wa tarakimu 6 tuliomtumia kwa SMS.',
                      )
                    : tr(
                        'Ask the customer for the 6-digit delivery code shown in their app.',
                        'Muombe mteja msimbo wa tarakimu 6 unaoonekana kwenye programu yake.',
                      ),
                style: TextStyles.body,
              ),
            ],
          ),
        ),
        ServiceDetailsCard(jobId: job.id, leg: ServiceLeg.dropoff),
        const SizedBox(height: AppSizes.md),
        if (!mock && home.driverStatus != DriverStatus.delivered) ...[
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: 8,
            ),
            decoration: const InputDecoration(
              counterText: '',
              hintText: '000000',
            ),
          ),
          if (home.errorMessage != null) ...[
            const SizedBox(height: AppSizes.xs),
            Text(
              home.errorMessage!,
              style: TextStyles.caption.copyWith(color: context.colors.error),
            ),
          ],
          const SizedBox(height: AppSizes.sm),
        ],
        if (home.driverStatus == DriverStatus.delivered)
          PrimaryButton(
            label: tr('Complete trip', 'Kamilisha safari'),
            icon: Icons.check_circle_rounded,
            isLoading: home.isSubmitting,
            onPressed: () => ref.read(homeProvider.notifier).completeTrip(),
          )
        else
          PrimaryButton(
            label: mock
                ? tr('Confirm delivery', 'Thibitisha kufikishwa')
                : tr('Verify code', 'Thibitisha msimbo'),
            icon: Icons.check_circle_rounded,
            isLoading: home.isSubmitting,
            onPressed: () {
              if (mock) {
                ref.read(homeProvider.notifier).advanceStage();
              } else {
                ref.read(homeProvider.notifier).verifyDeliveryOtp(_code.text);
              }
            },
          ),
      ],
    );
  }
}
