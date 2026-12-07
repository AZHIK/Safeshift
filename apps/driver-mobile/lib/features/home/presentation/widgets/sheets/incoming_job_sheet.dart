import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../../core/config/env_config.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/widgets/buttons/primary_button.dart';
import '../../../../../core/widgets/cards/info_card.dart';
import '../../../providers/home_provider.dart';
import 'cargo_review_sheet.dart';
import 'load_details.dart';
import 'sheet_handle.dart';

String _tzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

/// Supabase project URL used to resolve the icons the catalogue serves.
final _iconBaseUrl = EnvConfig.current.supabaseUrl;

/// Full-height incoming-job request card with a 15s countdown ring.
class IncomingJobSheet extends ConsumerWidget {
  const IncomingJobSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final job = home.incomingJob;
    if (job == null) {
      return const Padding(
        padding: EdgeInsets.all(AppSizes.lg),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final progress = home.countdownSeconds / 15;
    return Column(
      children: [
        Expanded(
          child: ListView(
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
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 6,
                        backgroundColor: context.colors.outlineVariant,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          context.colors.secondary,
                        ),
                      ),
                    ),
                    Text(
                      '${home.countdownSeconds}s',
                      style: TextStyles.title.copyWith(fontSize: 16),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSizes.sm),
              Center(
                child: Text(
                  tr(
                    'New job request · ${job.pickupDistanceKm.toStringAsFixed(1)} km away',
                    'Ombi jipya la kazi · km ${job.pickupDistanceKm.toStringAsFixed(1)}',
                  ),
                  style: TextStyles.body.copyWith(
                    color: context.colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: AppSizes.md),
              InfoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (job.cargoPhotoPaths.isNotEmpty) ...[
                      CargoPhotoStrip(job: job),
                      const SizedBox(height: AppSizes.md),
                    ],
                    Row(
                      children: [
                        Icon(
                          Icons.location_on_rounded,
                          size: 18,
                          color: context.colors.secondary,
                        ),
                        const SizedBox(width: AppSizes.sm),
                        Expanded(
                          child: Text(job.pickup, style: TextStyles.title),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSizes.sm),
                    Row(
                      children: [
                        Icon(
                          Icons.flag_rounded,
                          size: 18,
                          color: context.colors.error,
                        ),
                        const SizedBox(width: AppSizes.sm),
                        Expanded(
                          child: Text(job.destination, style: TextStyles.title),
                        ),
                      ],
                    ),
                    const Divider(height: AppSizes.lg),
                    Row(
                      children: [
                        Expanded(
                          child: _Meta(
                            label: tr('Cargo', 'Mzigo'),
                            value: job.cargoClass,
                            leading: CatalogIcon(
                              iconUrl: job.cargoIconUrl,
                              supabaseUrl: _iconBaseUrl,
                              fallbackIcon: Icons.inventory_2_outlined,
                              size: 16,
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _Meta(
                            label: tr('Trip', 'Safari'),
                            value: '${job.distanceKm.toStringAsFixed(1)} km',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSizes.sm),
                    Row(
                      children: [
                        Expanded(
                          child: _Meta(
                            label: tr('Customer', 'Mteja'),
                            value: job.customerName,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Estimated fare', 'Nauli inayokadiriwa'),
                                style: TextStyles.caption.copyWith(
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                _tzs(job.estimatedFareTzs),
                                style: TextStyles.headline.copyWith(
                                  fontSize: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    LoadDetails(job: job, showPhotoStrip: false),
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(
            AppSizes.lg,
            AppSizes.sm,
            AppSizes.lg,
            AppSizes.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => ref.read(homeProvider.notifier).declineJob(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Text(tr('Decline', 'Kataa')),
                ),
              ),
              const SizedBox(width: AppSizes.md),
              Expanded(
                flex: 2,
                child: PrimaryButton(
                  label: tr('Accept', 'Kubali'),
                  icon: Icons.check_rounded,
                  onPressed: () => ref.read(homeProvider.notifier).acceptJob(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.label, required this.value, this.leading});

  final String label;
  final String value;

  /// Optional catalogue icon shown next to the value.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyles.caption.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 6)],
            Flexible(child: Text(value, style: TextStyles.title)),
          ],
        ),
      ],
    );
  }
}
