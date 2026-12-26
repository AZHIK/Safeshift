import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/config/env_config.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../providers/vehicle_provider.dart';
import '../widgets/vehicle_photo_gallery.dart';

/// Supabase project URL used to resolve the icons the catalogue serves.
final _iconBaseUrl = EnvConfig.current.supabaseUrl;

/// Pushed route: driver's registered vehicle.
class VehicleScreen extends ConsumerWidget {
  const VehicleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicleAsync = ref.watch(vehicleStateProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Vehicle', 'Gari'))),
      body: vehicleAsync.when(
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
                        ref.read(vehicleStateProvider.notifier).refresh(),
                  ),
                ],
              ),
            ),
          );
        },
        data: (vehicle) {
          if (vehicle == null) {
            return Center(
              child: Text(
                tr('No vehicle assigned yet.', 'Bado hujapangiwa gari.'),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => ref.read(vehicleStateProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.all(AppSizes.lg),
              children: [
                const VehiclePhotoGallery(),
                const SizedBox(height: AppSizes.md),
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.primary.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: CatalogIcon(
                              iconUrl: vehicle.vehicleTypeIconUrl,
                              supabaseUrl: _iconBaseUrl,
                              fallbackIcon: Icons.local_shipping_rounded,
                              size: 32,
                              width: 72,
                              height: 48,
                            ),
                          ),
                          const SizedBox(width: AppSizes.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${vehicle.make ?? ''} ${vehicle.model ?? ''}'
                                      .trim(),
                                  style: TextStyles.title.copyWith(
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  '${vehicle.year ?? ''} · ${vehicle.color ?? ''}'
                                      .trim(),
                                  style: TextStyles.body,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: AppSizes.lg),
                      _Row(
                        label: tr('Plate number', 'Namba ya usajili'),
                        value: vehicle.registrationNumber,
                      ),
                      _Row(
                        label: tr('Class', 'Daraja'),
                        value: vehicle.vehicleType,
                      ),
                      _Row(
                        label: tr('Capacity', 'Uwezo wa kubeba'),
                        value: '${vehicle.capacityKg ?? 0} kg',
                      ),
                      _Row(
                        label: tr('Verification', 'Uthibitisho'),
                        value: vehicle.verificationStatus,
                      ),
                    ],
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

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyles.caption)),
          Text(value, style: TextStyles.title),
        ],
      ),
    );
  }
}
