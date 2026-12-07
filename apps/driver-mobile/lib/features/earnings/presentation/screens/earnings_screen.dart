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
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../providers/earnings_provider.dart';
import '../widgets/earnings_chart.dart';
import '../widgets/earnings_stat_card.dart';

String _tzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

const double _commissionRate = 0.15;

/// Pushed route: earnings dashboard with segment control + bar chart.
class EarningsScreen extends ConsumerWidget {
  const EarningsScreen({super.key});

  static const List<String> segments = <String>['Today', 'Week', 'Month'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segment = ref.watch(earningsSegmentProvider);
    final earningsAsync = ref.watch(earningsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Earnings', 'Mapato'))),
      body: earningsAsync.when(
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
                        ref.read(earningsProvider.notifier).refresh(),
                  ),
                ],
              ),
            ),
          );
        },
        data: (data) {
          final total = earningsTotalFor(data, segment);
          final trips = earningsTripsFor(data, segment);
          return RefreshIndicator(
            onRefresh: () => ref.read(earningsProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.all(AppSizes.lg),
              children: [
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        segment == 'Today'
                            ? tr('Today\'s earnings', 'Mapato ya leo')
                            : segment == 'Week'
                            ? tr('This week\'s earnings', 'Mapato ya wiki hii')
                            : tr(
                                'This month\'s earnings',
                                'Mapato ya mwezi huu',
                              ),
                        style: TextStyles.caption.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _tzs(total),
                        style: TextStyles.display.copyWith(fontSize: 32),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$trips trips',
                        style: TextStyles.body.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.md),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'Today',
                      label: Text(tr('Today', 'Leo')),
                    ),
                    ButtonSegment(
                      value: 'Week',
                      label: Text(tr('Week', 'Wiki')),
                    ),
                    ButtonSegment(
                      value: 'Month',
                      label: Text(tr('Month', 'Mwezi')),
                    ),
                  ],
                  selected: {segment},
                  onSelectionChanged: (s) => ref
                      .read(earningsSegmentProvider.notifier)
                      .setSegment(s.first),
                ),
                const SizedBox(height: AppSizes.md),
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Last 7 days', 'Siku 7 zilizopita'),
                        style: TextStyles.title,
                      ),
                      const SizedBox(height: AppSizes.md),
                      SizedBox(
                        height: 150,
                        child: EarningsChart(days: data.last7Days),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.md),
                Row(
                  children: [
                    EarningsStatCard(
                      label: tr('Net earnings', 'Mapato halisi'),
                      value: _tzs((total * (1 - _commissionRate)).round()),
                      icon: Icons.account_balance_wallet_rounded,
                    ),
                    const SizedBox(width: AppSizes.sm),
                    EarningsStatCard(
                      label: tr('Commission', 'Kamisheni'),
                      value: '${(_commissionRate * 100).round()}%',
                      icon: Icons.percent_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: AppSizes.md),
                PrimaryButton(
                  label: tr('Wallet & top-up', 'Pochi na kuongeza salio'),
                  icon: Icons.account_balance_wallet_rounded,
                  onPressed: () => context.push('/wallet'),
                ),
                const SizedBox(height: AppSizes.sm),
                PrimaryButton(
                  label: tr('Cash out', 'Toa pesa'),
                  icon: Icons.payments_rounded,
                  onPressed: () => AppSnackbar.showInfo(
                    context,
                    tr(
                      'Payouts are processed in Phase 5 settlement.',
                      'Malipo hushughulikiwa katika hatua ya malipo.',
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
