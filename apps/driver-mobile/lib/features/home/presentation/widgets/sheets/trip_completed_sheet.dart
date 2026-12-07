import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../../../core/widgets/buttons/primary_button.dart';
import '../../../../../core/widgets/cards/info_card.dart';
import '../../../providers/home_provider.dart';
import '../customer_rating_card.dart';
import 'sheet_handle.dart';

String _tzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

/// Trip-completed sheet: fare breakdown + rating prompt + go-back-online.
class TripCompletedSheet extends ConsumerStatefulWidget {
  const TripCompletedSheet({super.key});

  @override
  ConsumerState<TripCompletedSheet> createState() => _TripCompletedSheetState();
}

class _TripCompletedSheetState extends ConsumerState<TripCompletedSheet> {
  @override
  Widget build(BuildContext context) {
    final job = ref.watch(homeProvider).activeJob;
    if (job == null) return const SizedBox.shrink();
    final fare = job.estimatedFareTzs;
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
        Center(
          child: Icon(
            Icons.check_circle_rounded,
            size: 56,
            color: context.colors.secondary,
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        Center(
          child: Text(
            tr('Trip completed', 'Safari imekamilika'),
            style: TextStyles.headline,
          ),
        ),
        const SizedBox(height: AppSizes.md),
        InfoCard(
          child: Column(
            children: [
              _Row(
                label: tr('Trip fare', 'Nauli ya safari'),
                value: _tzs(fare),
                isTotal: true,
              ),
              const SizedBox(height: AppSizes.sm),
              Text(
                tr(
                  'Your payout is recorded after the customer payment settles. Check Earnings for confirmed amounts.',
                  'Malipo yako hurekodiwa baada ya malipo ya mteja kukamilika. Angalia Mapato kwa kiasi kilichothibitishwa.',
                ),
                textAlign: TextAlign.center,
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSizes.md),
        CustomerRatingCard(jobId: job.id, customerName: job.customerName),
        const SizedBox(height: AppSizes.sm),
        PrimaryButton(
          label: tr('Go back online', 'Rudi mtandaoni'),
          icon: Icons.bolt_rounded,
          onPressed: () => ref.read(homeProvider.notifier).goBackOnline(),
        ),
        TextButton(
          onPressed: () => context.push('/trips'),
          child: Text(tr('View trip details', 'Tazama maelezo ya safari')),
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
