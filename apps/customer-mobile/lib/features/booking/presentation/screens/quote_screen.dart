import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/config/env_config.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../providers/booking_provider.dart';
import '../../providers/quote_provider.dart';

/// Supabase project URL used to resolve the icons the catalogue serves.
final _iconBaseUrl = EnvConfig.current.supabaseUrl;

class QuoteScreen extends ConsumerWidget {
  const QuoteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(bookingProvider);
    final quoteAsync = ref.watch(quoteProvider);
    final currency = NumberFormat('#,##0');
    return Scaffold(
      appBar: AppBar(title: Text(tr('Your Quote', 'Bei Yako'))),
      body: draft == null
          ? Center(
              child: Text(
                tr(
                  'Start a booking to see your quote.',
                  'Anza agizo kuona bei yako.',
                ),
              ),
            )
          : quoteAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) {
                final failure = ErrorHandler.map(error, stackTrace: stack);
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSizes.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(failure.message, textAlign: TextAlign.center),
                        const SizedBox(height: AppSizes.md),
                        PrimaryButton(
                          label: tr('Try again', 'Jaribu tena'),
                          onPressed: () => ref.invalidate(quoteProvider),
                        ),
                      ],
                    ),
                  ),
                );
              },
              data: (quote) => quote == null
                  ? Center(
                      child: Text(
                        tr(
                          'Could not load quote.',
                          'Imeshindikana kupakia bei.',
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSizes.lg,
                        AppSizes.md,
                        AppSizes.lg,
                        AppSizes.lg,
                      ),
                      children: <Widget>[
                        InfoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                tr('Your route', 'Njia yako'),
                                style: TextStyles.title,
                              ),
                              const SizedBox(height: AppSizes.md),
                              _RouteLine(
                                icon: Icons.trip_origin_rounded,
                                color: context.colors.secondary,
                                label: draft.pickup.name,
                                district: draft.pickup.district,
                              ),
                              Padding(
                                padding: const EdgeInsets.only(left: 11),
                                child: Container(
                                  width: 2,
                                  height: 18,
                                  color: context.colors.outlineVariant,
                                ),
                              ),
                              _RouteLine(
                                icon: Icons.location_on_rounded,
                                color: context.colors.error,
                                label: draft.destination.name,
                                district: draft.destination.district,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSizes.md),
                        InfoCard(
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 66,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: context.colors.primary.withValues(
                                    alpha: 0.1,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: CatalogIcon(
                                  iconUrl: draft.vehicleClass.iconUrl,
                                  supabaseUrl: _iconBaseUrl,
                                  fallbackIcon: Icons.local_shipping_outlined,
                                  color: context.colors.primary,
                                  size: 24,
                                  width: 60,
                                  height: 40,
                                ),
                              ),
                              const SizedBox(width: AppSizes.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      draft.vehicleClass.name,
                                      style: TextStyles.title,
                                    ),
                                    Text(
                                      draft.vehicleClass.capacityLabel,
                                      style: TextStyles.caption.copyWith(
                                        color: context.colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                tr('Vehicle', 'Gari'),
                                style: TextStyles.caption.copyWith(
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSizes.md),
                        InfoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                tr('Price breakdown', 'Mchanganuo wa bei'),
                                style: TextStyles.title,
                              ),
                              const SizedBox(height: AppSizes.md),
                              _PriceRow(
                                label: tr('Base fee', 'Ada ya msingi'),
                                value: quote.baseFee,
                                format: currency,
                              ),
                              _PriceRow(
                                label: tr('Distance', 'Umbali'),
                                value: quote.distanceFee,
                                format: currency,
                              ),
                              _PriceRow(
                                label: tr(
                                  'Estimated time',
                                  'Muda unaokadiriwa',
                                ),
                                value: quote.timeFee,
                                format: currency,
                              ),
                              if (quote.cargoHandlingFee > 0)
                                _PriceRow(
                                  label: tr(
                                    'Cargo handling',
                                    'Ushughulikiaji wa mzigo',
                                  ),
                                  value: quote.cargoHandlingFee,
                                  format: currency,
                                ),
                              const Divider(height: AppSizes.lg),
                              _PriceRow(
                                label: tr('Subtotal', 'Jumla ndogo'),
                                value: quote.subtotal,
                                format: currency,
                              ),
                              _PriceRow(
                                label: 'VAT',
                                value: quote.vat,
                                format: currency,
                              ),
                              const Divider(height: AppSizes.lg),
                              _PriceRow(
                                label: tr(
                                  'Estimated total',
                                  'Jumla inayokadiriwa',
                                ),
                                value: quote.total,
                                format: currency,
                                isTotal: true,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSizes.md),
                        Text(
                          tr(
                            'This is an estimate. Final price may adjust if cargo details change.',
                            'Hii ni makadirio. Bei ya mwisho inaweza kubadilika maelezo ya mzigo yakibadilika.',
                          ),
                          style: TextStyles.caption.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
            ),
      bottomNavigationBar: draft == null
          ? null
          : quoteAsync.maybeWhen(
              data: (quote) => quote == null
                  ? null
                  : SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSizes.lg,
                          AppSizes.sm,
                          AppSizes.lg,
                          AppSizes.md,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            PrimaryButton(
                              label: tr('Accept Quote', 'Kubali Bei'),
                              onPressed: () => context.push('/matching'),
                            ),
                            TextButton(
                              onPressed: () => context.pop(),
                              child: Text(tr('Edit Booking', 'Hariri Agizo')),
                            ),
                          ],
                        ),
                      ),
                    ),
              orElse: () => null,
            ),
    );
  }
}

class _RouteLine extends StatelessWidget {
  const _RouteLine({
    required this.icon,
    required this.color,
    required this.label,
    required this.district,
  });
  final IconData icon;
  final Color color;
  final String label;
  final String district;
  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Icon(icon, size: 22, color: color),
      const SizedBox(width: AppSizes.sm),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: TextStyles.title.copyWith(fontSize: 12)),
            Text(
              district,
              style: TextStyles.caption.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.label,
    required this.value,
    required this.format,
    this.isTotal = false,
  });
  final String label;
  final num value;
  final NumberFormat format;
  final bool isTotal;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 16 : 13,
              color: isTotal
                  ? context.colors.onSurface
                  : context.colors.onSurfaceVariant,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        Text(
          'TZS ${format.format(value)}',
          style: TextStyle(
            fontSize: isTotal ? 18 : 13,
            color: context.colors.onSurface,
            fontWeight: isTotal ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
