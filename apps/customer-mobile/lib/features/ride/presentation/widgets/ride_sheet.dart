import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/config/env_config.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/sheets/address_suggestion_sheet.dart';
import '../../../../shared/models/ride_place.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../data/ride_repository.dart';
import '../../providers/ride_provider.dart';
import '../../../phase9/presentation/phase9_screens.dart';
import 'parcel_dialog.dart';
import 'move_rating_card.dart';
import 'payment_dialog.dart';

final _tzs = NumberFormat('#,##0');

/// Supabase project URL used to resolve the icons the catalogue serves.
final _iconBaseUrl = EnvConfig.current.supabaseUrl;

int? _totalFor(RideState ride, String? vehicleId) {
  if (vehicleId != null &&
      vehicleId == ride.vehicleClass?.id &&
      ride.quoteTotal != null) {
    return ride.quoteTotal!.round();
  }
  return null;
}

String _formatTzs(int? amount) {
  if (amount == null) return tr('Get quote', 'Pata bei');
  return 'TZS ${_tzs.format(amount)}';
}

/// The morphing bottom sheet content. One widget, all stages.
class RideSheetBody extends ConsumerWidget {
  const RideSheetBody({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final vehiclesAsync = ref.watch(rideVehicleTypesProvider);
    vehiclesAsync.whenData((vehicles) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(rideProvider.notifier).ensureVehicleSelected(vehicles);
      });
    });
    // Bottom inset = system gesture + nav height allowance so the
    // Confirm CTA is never hidden behind the bottom NavigationBar.
    final bottomInset =
        MediaQuery.paddingOf(context).bottom + kBottomNavigationBarHeight + 28;
    return ListView(
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(18, 10, 18, bottomInset),
      children: [
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: context.colors.outlineVariant,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: switch (ride.stage) {
            RideStage.idle => const _IdleSearch(key: ValueKey('idle')),
            RideStage.route ||
            RideStage.vehicle ||
            RideStage.confirm => _RouteAndVehicles(
              key: const ValueKey('route'),
              vehiclesAsync: vehiclesAsync,
            ),
            RideStage.searching => const _SearchingView(
              key: ValueKey('searching'),
            ),
            RideStage.tracking => const _TrackingView(
              key: ValueKey('tracking'),
            ),
            RideStage.done => const _DoneView(key: ValueKey('done')),
          },
        ),
      ],
    );
  }
}

class _IdleSearch extends ConsumerWidget {
  const _IdleSearch({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final notifier = ref.read(rideProvider.notifier);
    final savedPlacesAsync = ref.watch(rideSavedPlacesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Karibu back', 'Karibu tena'), style: TextStyles.headline),
        const SizedBox(height: 4),
        Text(
          tr('Your next move, made easy.', 'Safari yako ijayo, kwa urahisi.'),
          style: TextStyles.body.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        _RouteInputs(
          onPickup: () => showAddressSuggestionSheet(
            context: context,
            title: tr('Choose pickup', 'Chagua mahali pa kuchukua'),
            hintText: tr('Search pickup location', 'Tafuta mahali pa kuchukua'),
            onSelected: notifier.setPickup,
          ),
          onDestination: () => showAddressSuggestionSheet(
            context: context,
            title: tr('Where to?', 'Unaenda wapi?'),
            hintText: tr('Search destination', 'Tafuta unakoenda'),
            onSelected: notifier.setDestination,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          tr('Saved places', 'Maeneo yaliyohifadhiwa'),
          style: TextStyles.caption.copyWith(
            color: context.colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        savedPlacesAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (_, _) => Text(
            tr(
              'Could not load saved places.',
              'Imeshindikana kupakia maeneo yaliyohifadhiwa.',
            ),
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          data: (places) => places.isEmpty
              ? Text(
                  tr(
                    'Save addresses in your profile to use them here.',
                    'Hifadhi anwani kwenye wasifu wako ili uzitumie hapa.',
                  ),
                  style: TextStyles.caption.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                )
              : Column(
                  children: [
                    for (final place in places.take(5)) ...[
                      _SavedPlaceTile(
                        icon: _savedPlaceIcon(place),
                        title: place.label?.isNotEmpty == true
                            ? place.label!
                            : place.name,
                        subtitle: place.district.isNotEmpty
                            ? place.district
                            : place.name,
                        onTap: () => notifier.setDestination(place),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
        ),
        if (ride.hasRoute) ...[
          const SizedBox(height: 14),
          PrimaryButton(
            label: tr('See vehicles', 'Tazama magari'),
            icon: Icons.arrow_forward_rounded,
            onPressed: () => notifier.backToRoute(),
          ),
        ],
      ],
    );
  }
}

IconData _savedPlaceIcon(RidePlace place) {
  final label = (place.label ?? '').toLowerCase();
  if (label.contains('home')) return Icons.home_rounded;
  if (label.contains('work') || label.contains('office')) {
    return Icons.work_rounded;
  }
  if (label.contains('airport')) return Icons.flight_rounded;
  return Icons.place_rounded;
}

class _RouteAndVehicles extends ConsumerWidget {
  const _RouteAndVehicles({super.key, required this.vehiclesAsync});
  final AsyncValue<List<VehicleTypeOption>> vehiclesAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final notifier = ref.read(rideProvider.notifier);
    final cargoAsync = ref.watch(rideCargoTypesProvider);
    final total = _totalFor(ride, ride.vehicleClass?.id);
    final pickup = ride.pickup;
    // Polls every 25 s while this picker is on screen; stops when it closes.
    final availability = pickup == null
        ? null
        : ref.watch(vehicleAvailabilityProvider(pickupPointOf(pickup))).value;
    final selectedAvailability = availability == null
        ? null
        : (availability[ride.vehicleClass?.id] ??
              VehicleAvailability.unavailable);
    final scheduledLater =
        ride.scheduledAt != null &&
        ride.scheduledAt!.isAfter(
          DateTime.now().add(const Duration(minutes: 45)),
        );
    final mustSchedule =
        ride.vehicleClass != null &&
        (selectedAvailability?.isNone ?? false) &&
        !scheduledLater;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RouteInputs(
          onPickup: () => showAddressSuggestionSheet(
            context: context,
            title: tr('Choose pickup', 'Chagua mahali pa kuchukua'),
            hintText: tr('Search pickup location', 'Tafuta mahali pa kuchukua'),
            onSelected: notifier.setPickup,
          ),
          onDestination: () => showAddressSuggestionSheet(
            context: context,
            title: tr('Where to?', 'Unaenda wapi?'),
            hintText: tr('Search destination', 'Tafuta unakoenda'),
            onSelected: notifier.setDestination,
          ),
          showSwap: true,
        ),
        const SizedBox(height: 8),
        const _StopsEditor(),
        const SizedBox(height: 14),
        Text(
          tr('What are you moving?', 'Unahamisha nini?'),
          style: TextStyles.title.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(
          tr(
            'Cargo type + parcel details help us size the vehicle.',
            'Aina ya mzigo + maelezo yake hutusaidia kuchagua ukubwa wa gari.',
          ),
          style: TextStyles.caption.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        cargoAsync.when(
          loading: () => const SizedBox(
            height: 38,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (_, _) => Text(
            tr(
              'Could not load cargo types.',
              'Imeshindikana kupakia aina za mizigo.',
            ),
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          data: (cargoTypes) => cargoTypes.isEmpty
              ? const CatalogEmptyNotice(kind: CatalogKind.cargo)
              : SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: cargoTypes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final c = cargoTypes[i];
                      final sel = c.id == ride.cargo?.id;
                      return ChoiceChip(
                        label: Text(c.name),
                        avatar: CatalogIcon(
                          iconUrl: c.iconUrl,
                          supabaseUrl: _iconBaseUrl,
                          fallbackIcon: Icons.category_rounded,
                          size: 16,
                          color: sel
                              ? context.colors.onPrimary
                              : context.colors.onSurfaceVariant,
                        ),
                        selected: sel,
                        showCheckmark: false,
                        selectedColor: context.colors.primary,
                        labelStyle: TextStyle(
                          color: sel
                              ? context.colors.onPrimary
                              : context.colors.onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                        onSelected: (_) => notifier.selectCargo(c),
                      );
                    },
                  ),
                ),
        ),
        const SizedBox(height: 10),
        _ParcelCard(onTap: () => showParcelDialog(context, ref)),
        const SizedBox(height: 10),
        const _RecipientCard(),
        const SizedBox(height: 16),
        if (!ride.hasRequiredParcelDetails) ...[
          InfoCard(
            child: Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  color: context.colors.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(
                      'Describe your parcel (value + at least one photo) to see vehicles and a price.',
                      'Eleza mzigo wako (thamani + angalau picha moja) kuona magari na bei.',
                    ),
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Row(
            children: [
              Text(
                tr('Choose a vehicle', 'Chagua gari'),
                style: TextStyles.title.copyWith(fontSize: 15),
              ),
              const Spacer(),
              _SchedulePill(),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Sized from your route + parcel above.',
              'Imekadiriwa kutokana na njia yako + mzigo hapo juu.',
            ),
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          vehiclesAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text(
              tr(
                'Could not load vehicle types.',
                'Imeshindikana kupakia aina za magari.',
              ),
              style: TextStyles.caption.copyWith(color: context.colors.error),
            ),
            data: (vehicles) {
              final compatible = vehicles
                  .where(
                    (v) => canVehicleCarryCargo(
                      v,
                      ride.cargo,
                      ride.parcelWeightKg,
                    ),
                  )
                  .toList(growable: false);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ref
                    .read(rideProvider.notifier)
                    .applyVehicleAvailability(availability, compatible);
              });
              // Available first, then busy, then none; catalogue order
              // (smallest first) within each group.
              final ordered = availability == null
                  ? compatible
                  : ([...compatible.indexed]..sort((a, b) {
                          int rank(VehicleTypeOption v) =>
                              (availability[v.id] ??
                                      VehicleAvailability.unavailable)
                                  .rank;
                          final byRank = rank(a.$2).compareTo(rank(b.$2));
                          return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
                        }))
                        .map((e) => e.$2)
                        .toList(growable: false);
              return compatible.isEmpty
                  ? const CatalogEmptyNotice(kind: CatalogKind.vehicles)
                  : Column(
                      children: [
                        for (final v in ordered)
                          _VehicleTile(
                            vehicle: v,
                            availability: availability == null
                                ? null
                                : (availability[v.id] ??
                                      VehicleAvailability.unavailable),
                            selected: v.id == ride.vehicleClass?.id,
                            price: _totalFor(ride, v.id),
                            onTap: () => notifier.selectVehicle(v),
                          ),
                      ],
                    );
            },
          ),
          const SizedBox(height: 12),
          const _ExtrasCard(),
          const SizedBox(height: 12),
          // Quote preview (shown once the parcel is described).
          InfoCard(
            selected: true,
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.lime.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tr(
                          '${ride.distanceKm.toStringAsFixed(1)} km · ${ride.durationMin} min',
                          'km ${ride.distanceKm.toStringAsFixed(1)} · dakika ${ride.durationMin}',
                        ),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _formatTzs(total),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    CatalogIcon(
                      iconUrl: ride.vehicleClass?.iconUrl,
                      supabaseUrl: _iconBaseUrl,
                      fallbackIcon: Icons.local_shipping_outlined,
                      size: 16,
                      color: context.colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${ride.vehicleClass?.name ?? 'Vehicle'} · ${ride.vehicleClass?.capacityLabel ?? ''} · ${ride.scheduledLabel}',
                        style: TextStyles.caption.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                if (ride.hasParcelDetails) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 14,
                        color: context.colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          [
                            if ((ride.parcelDescription ?? '')
                                .trim()
                                .isNotEmpty)
                              ride.parcelDescription!.trim().length > 36
                                  ? '${ride.parcelDescription!.trim().substring(0, 36)}…'
                                  : ride.parcelDescription!.trim(),
                            if (ride.parcelWeightKg != null)
                              '${ride.parcelWeightKg!.toStringAsFixed(ride.parcelWeightKg! % 1 == 0 ? 0 : 1)} kg',
                            if (ride.parcelVolumeM3 != null)
                              '${ride.parcelVolumeM3!.toStringAsFixed(ride.parcelVolumeM3! % 1 == 0 ? 0 : 1)} m³',
                            if (ride.parcelValueTzs != null)
                              'TZS ${_tzs.format(ride.parcelValueTzs!)}',
                            if (ride.parcelPhotoPaths.isNotEmpty)
                              '${ride.parcelPhotoPaths.length} photos',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyles.caption.copyWith(
                            color: context.colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (ride.quote != null) _QuoteExtras(quote: ride.quote!),
              ],
            ),
          ),
        ],
        if (ride.isQuoting)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (ride.isRouting)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (ride.routeError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              ride.routeError!,
              style: TextStyles.caption.copyWith(color: context.colors.error),
            ),
          ),
        if (ride.errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              ride.errorMessage!,
              style: TextStyles.caption.copyWith(color: context.colors.error),
            ),
          ),
        const SizedBox(height: 12),
        _PaymentTile(onTap: () => showPaymentDialog(context)),
        const SizedBox(height: 12),
        if (mustSchedule)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr(
                'No ${ride.vehicleClass!.name} drivers are near your pickup right now. Schedule it for later or choose another vehicle.',
                'Hakuna madereva wa ${ride.vehicleClass!.name} karibu na mahali pa kuchukua kwa sasa. Panga baadaye au chagua gari lingine.',
              ),
              style: TextStyles.caption.copyWith(
                color: context.colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        PrimaryButton(
          label: mustSchedule
              ? tr('Schedule this move', 'Panga safari hii')
              : total == null
              ? tr('Confirm Move', 'Thibitisha Safari')
              : tr(
                  'Confirm Move · TZS ${_tzs.format(total)}',
                  'Thibitisha Safari · TZS ${_tzs.format(total)}',
                ),
          icon: mustSchedule ? Icons.schedule_rounded : Icons.bolt_rounded,
          isLoading: ride.isSubmitting || ride.isQuoting,
          onPressed:
              ride.hasRoute &&
                  !ride.isQuoting &&
                  ride.vehicleClass != null &&
                  ride.parcelValueTzs != null &&
                  ride.parcelValueTzs! > 0 &&
                  ride.parcelPhotoPaths.isNotEmpty
              ? (mustSchedule
                    ? () => _SchedulePill.pick(context, ref)
                    : () => ref
                          .read(rideProvider.notifier)
                          .confirmAndFindDriver())
              : null,
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            tr(
              'Final price may adjust if cargo changes',
              'Bei ya mwisho inaweza kubadilika mzigo ukibadilika',
            ),
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Payment selection is saved with the booking. A mobile-money prompt is sent
/// after delivery; cash is recorded by the driver only after collection.
class _PaymentTile extends ConsumerWidget {
  const _PaymentTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final method = ref.watch(rideProvider).paymentMethod;
    final tint = method.iconColor(Theme.of(context).brightness);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: InfoCard(
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(method.icon, color: tint),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Payment after delivery', 'Malipo baada ya kufikishwa'),
                    style: TextStyle(
                      fontSize: 10,
                      color: context.colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          method.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tr('Change', 'Badilisha'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: context.colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteInputs extends ConsumerWidget {
  const _RouteInputs({
    required this.onPickup,
    required this.onDestination,
    this.showSwap = false,
  });
  final VoidCallback onPickup;
  final VoidCallback onDestination;
  final bool showSwap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.outlineVariant),
        boxShadow: AppColors.cardShadow,
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const SizedBox(width: 6),
          Column(
            children: [
              Icon(
                Icons.trip_origin_rounded,
                color: context.colors.secondary,
                size: 26,
              ),
              const SizedBox(
                height: 30,
                child: VerticalDivider(width: 2, thickness: 2),
              ),
              Icon(
                Icons.location_on_rounded,
                color: context.colors.error,
                size: 26,
              ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              children: [
                _InputRow(
                  hint: tr('Pickup location', 'Mahali pa kuchukua'),
                  value: ride.pickup?.name,
                  onTap: onPickup,
                ),
                const Divider(height: 12),
                _InputRow(
                  hint: tr('Where to?', 'Unaenda wapi?'),
                  value: ride.destination?.name,
                  onTap: onDestination,
                ),
              ],
            ),
          ),
          if (showSwap)
            IconButton(
              onPressed: () => ref.read(rideProvider.notifier).swap(),
              icon: const Icon(Icons.swap_vert_rounded, size: 22),
              style: IconButton.styleFrom(
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                minimumSize: const Size(48, 48),
              ),
            ),
        ],
      ),
    );
  }
}

class _InputRow extends StatelessWidget {
  const _InputRow({required this.hint, this.value, required this.onTap});
  final String hint;
  final String? value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value ?? hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: value == null ? FontWeight.w400 : FontWeight.w700,
                color: value == null
                    ? context.colors.onSurfaceVariant
                    : context.colors.onSurface,
              ),
            ),
          ),
          Icon(
            Icons.search_rounded,
            size: 20,
            color: context.colors.onSurfaceVariant,
          ),
        ],
      ),
    ),
  );
}

class _SavedPlaceTile extends StatelessWidget {
  const _SavedPlaceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: context.colors.outlineVariant),
    ),
    elevation: 2,
    shadowColor: const Color(0x144E5E73),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 26, color: context.colors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    ),
  );
}

class _VehicleTile extends StatelessWidget {
  const _VehicleTile({
    required this.vehicle,
    required this.availability,
    required this.selected,
    required this.price,
    required this.onTap,
  });
  final VehicleTypeOption vehicle;

  /// Null while unknown; then no availability line is shown.
  final VehicleAvailability? availability;
  final bool selected;
  final int? price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Opacity(
      // Still tappable: the customer can choose it and schedule for later.
      opacity: (availability?.isNone ?? false) && !selected ? 0.55 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.brandGradient : null,
            color: selected ? null : context.colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? Colors.transparent
                  : context.colors.outlineVariant,
            ),
            boxShadow: AppColors.cardShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: CatalogIcon(
                  iconUrl: vehicle.iconUrl,
                  supabaseUrl: _iconBaseUrl,
                  fallbackIcon: Icons.local_shipping_outlined,
                  color: selected ? Colors.white : context.colors.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vehicle.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: selected
                            ? Colors.white
                            : context.colors.onSurface,
                      ),
                    ),
                    Text(
                      vehicle.description.isNotEmpty
                          ? '${vehicle.capacityLabel} · ${vehicle.description}'
                          : vehicle.capacityLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: selected
                            ? Colors.white.withValues(alpha: 0.85)
                            : context.colors.onSurfaceVariant,
                      ),
                    ),
                    if (availability != null)
                      _AvailabilityLine(
                        availability: availability!,
                        onBrand: selected,
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatTzs(price),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: selected ? Colors.white : context.colors.onSurface,
                    ),
                  ),
                  Text(
                    selected
                        ? tr('Selected', 'Imechaguliwa')
                        : vehicle.capacityLabel,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? AppColors.lime
                          : context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "≈ 4 min away", "Busy · may take longer" or "None nearby · schedule".
class _AvailabilityLine extends StatelessWidget {
  const _AvailabilityLine({required this.availability, required this.onBrand});

  final VehicleAvailability availability;
  final bool onBrand;

  @override
  Widget build(BuildContext context) {
    final (label, icon, tone) = switch (availability.status) {
      VehicleAvailabilityStatus.available => (
        availability.etaMin == null
            ? tr('Drivers nearby', 'Madereva wako karibu')
            : tr(
                '≈ ${availability.etaMin} min away',
                '≈ dakika ${availability.etaMin}',
              ),
        Icons.bolt_rounded,
        context.colors.secondary,
      ),
      VehicleAvailabilityStatus.limited => (
        tr('Busy · may take longer', 'Shughuli nyingi · inaweza kuchukua muda'),
        Icons.hourglass_bottom_rounded,
        context.colors.tertiary,
      ),
      VehicleAvailabilityStatus.none => (
        tr('None nearby now · schedule', 'Hakuna karibu sasa · panga'),
        Icons.schedule_rounded,
        context.colors.onSurfaceVariant,
      ),
    };
    final color = onBrand ? AppColors.lime : tone;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Parcel summary card — opens the dialog, never a new screen.
class _ParcelCard extends ConsumerWidget {
  const _ParcelCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final done = ride.hasParcelDetails;
    final subtitle = done
        ? [
            if ((ride.parcelDescription ?? '').trim().isNotEmpty)
              ride.parcelDescription!.trim().length > 42
                  ? '${ride.parcelDescription!.trim().substring(0, 42)}…'
                  : ride.parcelDescription!.trim(),
            if (ride.parcelWeightKg != null)
              '${ride.parcelWeightKg!.toStringAsFixed(ride.parcelWeightKg! % 1 == 0 ? 0 : 1)} kg',
            if (ride.parcelValueTzs != null)
              'TZS ${_tzs.format(ride.parcelValueTzs!)}',
            if (ride.parcelPhotoPaths.isNotEmpty)
              '${ride.parcelPhotoPaths.length} photo${ride.parcelPhotoPaths.length > 1 ? 's' : ''}',
          ].join(' · ')
        : tr(
            'Photos, weight & approx. value — helps driver prepare',
            'Picha, uzito na thamani ya takriban — humsaidia dereva kujiandaa',
          );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: InfoCard(
        selected: done,
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                gradient: done ? AppColors.brandGradient : null,
                color: done ? null : Theme.of(context).scaffoldBackgroundColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                done ? Icons.check_rounded : Icons.inventory_2_outlined,
                color: done ? Colors.white : context.colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('Describe your parcel', 'Eleza mzigo wako'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (done)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: context.colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'ADDED',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: context.colors.onSecondaryContainer,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _SchedulePill extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final label = ride.scheduledLabel;
    final foreground = ride.isScheduled
        ? context.colors.onPrimary
        : context.colors.onSurfaceVariant;
    return InkWell(
      onTap: () => pick(context, ref),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: ride.isScheduled
              ? context.colors.primary
              : context.colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule_rounded, size: 14, color: foreground),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the pickup-time chooser. Also used by the Confirm button when no
  /// driver of the chosen vehicle is nearby.
  static Future<void> pick(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(rideProvider.notifier);
    final current = ref.read(rideProvider).scheduledAt;
    final now = DateTime.now();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bolt_rounded),
              title: Text(tr('Now', 'Sasa')),
              trailing: current == null
                  ? Icon(Icons.check_rounded, color: context.colors.primary)
                  : null,
              onTap: () => Navigator.pop(context, 'now'),
            ),
            ListTile(
              leading: const Icon(Icons.schedule_rounded),
              title: Text(tr('In 1 hour', 'Baada ya saa 1')),
              onTap: () => Navigator.pop(context, 'hour'),
            ),
            ListTile(
              leading: const Icon(Icons.calendar_month_rounded),
              title: Text(
                current == null
                    ? tr('Choose date & time', 'Chagua tarehe na muda')
                    : tr('Change date & time', 'Badilisha tarehe na muda'),
              ),
              onTap: () => Navigator.pop(context, 'pick'),
            ),
            if (current != null)
              ListTile(
                leading: const Icon(Icons.close_rounded),
                title: Text(tr('Clear schedule', 'Futa ratiba')),
                onTap: () => Navigator.pop(context, 'clear'),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;

    switch (choice) {
      case 'now':
      case 'clear':
        notifier.setScheduledAt(null);
        return;
      case 'hour':
        notifier.setScheduledAt(now.add(const Duration(hours: 1)));
        return;
      case 'pick':
        if (!context.mounted) return;
        final initial = current ?? now.add(const Duration(hours: 1));
        final date = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateUtils.dateOnly(now),
          lastDate: DateUtils.dateOnly(now.add(const Duration(days: 60))),
          helpText: tr('Pickup date', 'Tarehe ya kuchukua'),
        );
        if (date == null || !context.mounted) return;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(initial),
          helpText: tr('Pickup time', 'Muda wa kuchukua'),
        );
        if (time == null || !context.mounted) return;
        final at = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        if (at.isBefore(DateTime.now())) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Choose a pickup time in the future.',
                  'Chagua muda wa kuchukua ulio mbele.',
                ),
              ),
            ),
          );
          return;
        }
        notifier.setScheduledAt(at);
        return;
    }
  }
}

class _SearchingView extends ConsumerStatefulWidget {
  const _SearchingView({super.key});
  @override
  ConsumerState<_SearchingView> createState() => _SearchingViewState();
}

class _SearchingViewState extends ConsumerState<_SearchingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(rideProvider);
    final scheduledLater =
        ride.scheduledAt != null &&
        ride.scheduledAt!.isAfter(
          DateTime.now().add(const Duration(minutes: 45)),
        );
    return Column(
      children: [
        const SizedBox(height: 8),
        SizedBox(
          height: 140,
          width: 140,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Stack(
              alignment: Alignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 60 + ((_c.value + i / 3) % 1) * 80,
                    height: 60 + ((_c.value + i / 3) % 1) * 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.colors.primary.withValues(
                        alpha: (0.28 * (1 - ((_c.value + i / 3) % 1))).clamp(
                          0.0,
                          0.3,
                        ),
                      ),
                    ),
                  ),
                Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(
                    gradient: AppColors.brandGradient,
                    shape: BoxShape.circle,
                    boxShadow: AppColors.glowShadow,
                  ),
                  child: const Icon(
                    Icons.local_shipping_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          scheduledLater
              ? tr('Move scheduled', 'Safari imepangwa')
              : tr('Finding nearby drivers…', 'Inatafuta madereva wa karibu…'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          scheduledLater
              ? tr(
                  'We will start searching 45 minutes before pickup',
                  'Tutaanza kutafuta dakika 45 kabla ya kuchukua',
                )
              : tr(
                  'Looking for verified vehicles near your pickup',
                  'Inatafuta magari yaliyothibitishwa karibu na mahali pa kuchukua',
                ),
          textAlign: TextAlign.center,
          style: TextStyles.body.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        if (ride.isUploadingPhotos) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 4),
          Text(
            tr('Uploading parcel photos…', 'Inapakia picha za mzigo…'),
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
        if (ride.errorMessage != null) ...[
          const SizedBox(height: 10),
          Text(
            ride.errorMessage!,
            textAlign: TextAlign.center,
            style: TextStyles.caption.copyWith(
              color: scheduledLater
                  ? context.colors.onSurfaceVariant
                  : context.colors.error,
            ),
          ),
          if (!scheduledLater && ride.alternativeVehicles.isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                tr('Available now', 'Inapatikana sasa'),
                style: TextStyles.caption.copyWith(
                  fontWeight: FontWeight.w800,
                  color: context.colors.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (final option in ride.alternativeVehicles)
              _AlternativeVehicleTile(
                option: option,
                enabled: !ride.isSubmitting,
                onTap: () => _confirmSwitch(context, option.vehicle),
              ),
          ],
          if (!scheduledLater) ...[
            const SizedBox(height: 8),
            PrimaryButton(
              label: tr('Try again', 'Jaribu tena'),
              icon: Icons.refresh_rounded,
              isLoading: ride.isSubmitting,
              onPressed: () => ref.read(rideProvider.notifier).retryDispatch(),
            ),
          ],
        ],
        const SizedBox(height: 14),
        OutlinedButton(
          onPressed: () => ref.read(rideProvider.notifier).cancelSearch(),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: Text(tr('Cancel request', 'Ghairi ombi')),
        ),
      ],
    );
  }
}

extension on _SearchingViewState {
  Future<void> _confirmSwitch(
    BuildContext context,
    VehicleTypeOption vehicle,
  ) async {
    final current = ref.read(rideProvider).vehicleClass;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          tr('Switch to ${vehicle.name}?', 'Badili kwenda ${vehicle.name}?'),
        ),
        content: Text(
          tr(
            'We will cancel the ${current?.name ?? 'current'} request at no charge and look for a ${vehicle.name} instead. The price will be recalculated for the new vehicle.',
            'Tutaghairi ombi la ${current?.name ?? 'sasa'} bila malipo na kutafuta ${vehicle.name} badala yake. Bei itakokotolewa upya kwa gari jipya.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('Keep waiting', 'Endelea kusubiri')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('Switch', 'Badili')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(rideProvider.notifier).switchVehicleAndRedispatch(vehicle);
  }
}

class _AlternativeVehicleTile extends StatelessWidget {
  const _AlternativeVehicleTile({
    required this.option,
    required this.enabled,
    required this.onTap,
  });

  final AlternativeVehicle option;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final vehicle = option.vehicle;
    final drivers = option.driverCount;
    final subtitle = [
      if (vehicle.capacityLabel.isNotEmpty) vehicle.capacityLabel,
      tr(
        '$drivers driver${drivers == 1 ? '' : 's'} nearby',
        'Madereva $drivers wako karibu',
      ),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.colors.outlineVariant),
          ),
          child: Row(
            children: [
              CatalogIcon(
                iconUrl: vehicle.iconUrl,
                supabaseUrl: _iconBaseUrl,
                fallbackIcon: Icons.local_shipping_outlined,
                color: context.colors.primary,
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vehicle.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                tr('Switch', 'Badili'),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: enabled
                      ? context.colors.primary
                      : context.colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackingView extends ConsumerWidget {
  const _TrackingView({super.key});

  static String _statusLabel(String? status) => switch (status) {
    'accepted' ||
    'heading_to_pickup' => tr('Driver on the way', 'Dereva yuko njiani'),
    'arrived' => tr(
      'Driver has arrived at pickup',
      'Dereva amefika mahali pa kuchukua',
    ),
    'cargo_verified' => tr(
      'Driver verified the cargo',
      'Dereva amethibitisha mzigo',
    ),
    'loading' => tr('Loading your goods', 'Inapakia mizigo yako'),
    'in_transit' => tr(
      'On the way to the destination',
      'Njiani kuelekea unakoenda',
    ),
    'arrived_destination' => tr(
      'Driver has arrived at the destination',
      'Dereva amefika unakoenda',
    ),
    'delivered' => tr('Delivery confirmed', 'Kufikishwa kumethibitishwa'),
    'completed' => tr('Move completed', 'Safari imekamilika'),
    'cancelled' => tr('Move cancelled', 'Safari imeghairiwa'),
    'disputed' => tr('Move under review', 'Safari inakaguliwa'),
    _ => tr('Driver assigned', 'Dereva amepangiwa'),
  };

  /// Live ETA for the leg in progress, or the booked trip figures.
  static String _tripMetrics(RideState ride) {
    final eta = ride.liveEtaMin;
    final km = ride.liveRemainingKm;
    if (eta != null && km != null) {
      final minutes = eta <= 1
          ? tr('under a minute', 'chini ya dakika moja')
          : '$eta min';
      return switch (ride.jobStatus) {
        'in_transit' => tr(
          '$minutes to drop-off · ${km.toStringAsFixed(1)} km',
          '$minutes hadi kufikisha · km ${km.toStringAsFixed(1)}',
        ),
        _ => tr(
          'Arrives in $minutes · ${km.toStringAsFixed(1)} km',
          'Anafika baada ya $minutes · km ${km.toStringAsFixed(1)}',
        ),
      };
    }
    return tr(
      '${ride.distanceKm.toStringAsFixed(1)} km · ${ride.durationMin} min',
      'km ${ride.distanceKm.toStringAsFixed(1)} · dakika ${ride.durationMin}',
    );
  }

  /// Shown under the driver when their position has gone quiet.
  static String? _locationNote(RideState ride) {
    if (!ride.driverLocationFresh) {
      return tr('Location updating…', 'Mahali panasasishwa…');
    }
    final at = ride.driverLocationUpdatedAt;
    if (at == null) return null;
    final age = DateTime.now().difference(at.toLocal());
    if (age < const Duration(seconds: 90)) return null;
    return tr(
      'Location last updated ${age.inMinutes} min ago',
      'Mahali palisasishwa dakika ${age.inMinutes} zilizopita',
    );
  }

  static double _statusProgress(String? status) => switch (status) {
    'accepted' => 0.2,
    'heading_to_pickup' => 0.35,
    'arrived' => 0.5,
    'cargo_verified' => 0.58,
    'loading' => 0.65,
    'in_transit' => 0.8,
    'arrived_destination' => 0.9,
    'delivered' || 'completed' => 1.0,
    _ => 0.2,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final driver = ride.driver;
    final status = ride.jobStatus;
    final prePickup =
        status == null ||
        status == 'accepted' ||
        status == 'heading_to_pickup' ||
        status == 'arrived' ||
        status == 'cargo_verified' ||
        status == 'loading';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.52,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: context.colors.onSecondaryContainer,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _statusLabel(status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: context.colors.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              _tripMetrics(ride),
              style: TextStyles.caption.copyWith(
                color: context.colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        if (ride.isScheduled && prePickup) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 14,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(
                    'Scheduled for ${ride.scheduledLabel}',
                    'Imepangwa ${ride.scheduledLabel}',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.caption.copyWith(
                    color: context.colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: _statusProgress(status),
            minHeight: 6,
            backgroundColor: context.colors.surfaceContainerHighest,
            color: context.colors.primary,
          ),
        ),
        if (status == 'arrived' && ride.pickupFreeWaitEndsAt != null) ...[
          const SizedBox(height: 10),
          _PickupWaitBanner(endsAt: ride.pickupFreeWaitEndsAt!),
        ],
        const SizedBox(height: 12),
        InfoCard(
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: context.colors.primary.withValues(alpha: 0.12),
                child: Text(
                  driver == null
                      ? '?'
                      : driver.name
                            .split(' ')
                            .where((e) => e.isNotEmpty)
                            .map((e) => e[0])
                            .take(2)
                            .join(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            driver?.name ??
                                tr('SafeShift driver', 'Dereva wa SafeShift'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.verified_rounded,
                          size: 16,
                          color: context.colors.primary,
                        ),
                      ],
                    ),
                    Text(
                      '${(driver?.rating ?? 0) > 0 ? driver!.rating.toStringAsFixed(1) : 'New'} · ${driver?.vehicleClass ?? ride.vehicleClass?.name ?? 'Vehicle'} · ${_formatTzs(_totalFor(ride, ride.vehicleClass?.id))}',
                      style: TextStyles.caption.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    if (ride.driverLatitude != null &&
                        _locationNote(ride) != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        _locationNote(ride)!,
                        style: TextStyles.caption.copyWith(
                          color: context.colors.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          ride.paymentMethod.icon,
                          size: 13,
                          color: context.colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            tr(
                              'Paying with ${ride.paymentMethod.name}',
                              'Unalipa kwa ${ride.paymentMethod.name}',
                            ),
                            style: TextStyles.caption.copyWith(
                              color: context.colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton.filled(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      tr(
                        'Calling is not available yet',
                        'Kupiga simu bado hakupatikani',
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.call_rounded, size: 20),
                style: IconButton.styleFrom(
                  backgroundColor: context.colors.primary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ride.jobId == null
                    ? null
                    : () => shareTrip(context, ref, ride.jobId!),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(tr('Share', 'Shiriki')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ride.jobId == null
                    ? null
                    : () => raiseSos(context, ref, ride.jobId!),
                icon: Icon(
                  Icons.emergency_outlined,
                  size: 18,
                  color: context.colors.error,
                ),
                label: Text(
                  'SOS',
                  style: TextStyle(color: context.colors.error),
                ),
              ),
            ),
          ],
        ),
        if (_cancellableStatuses.contains(status)) ...[
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: ride.isSubmitting
                  ? null
                  : () => _confirmCancelMove(context, ref),
              child: Text(
                tr('Cancel move', 'Ghairi safari'),
                style: TextStyle(color: context.colors.error),
              ),
            ),
          ),
        ],
        if (ride.hasRecipient &&
            (status == 'in_transit' || status == 'arrived_destination')) ...[
          const SizedBox(height: 10),
          InfoCard(
            child: Row(
              children: [
                Icon(Icons.sms_outlined, color: context.colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(
                      'We texted the delivery code and tracking link to ${ride.recipientName ?? 'the recipient'} (${ride.recipientPhone}).',
                      'Tumemtumia ${ride.recipientName ?? 'mpokeaji'} (${ride.recipientPhone}) SMS yenye msimbo wa kufikisha na kiungo cha kufuatilia.',
                    ),
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: ride.isSubmitting
                      ? null
                      : () => ref
                            .read(rideProvider.notifier)
                            .resendDeliveryCode(),
                  child: Text(tr('Resend', 'Tuma tena')),
                ),
              ],
            ),
          ),
        ],
        if (ride.deliveryOtp != null) ...[
          const SizedBox(height: 10),
          InfoCard(
            child: Row(
              children: [
                Icon(Icons.password_rounded, color: context.colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(
                      'Give this delivery code to your driver',
                      'Mpe dereva wako msimbo huu wa kufikisha',
                    ),
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  ride.deliveryOtp!,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (ride.jobStatus == 'delivered' || ride.jobStatus == 'completed')
          _PaymentCollectionCard(ride: ride),
        if (ride.jobStatus == 'arrived_destination')
          PrimaryButton(
            label: tr('Confirm delivery', 'Thibitisha kufikishwa'),
            icon: Icons.check_rounded,
            isLoading: ride.isSubmitting,
            onPressed: () => ref.read(rideProvider.notifier).confirmDelivery(),
          ),
        if (ride.jobStatus == 'completed') ...[
          const SizedBox(height: 10),
          PrimaryButton(
            label: tr('Finish', 'Maliza'),
            icon: Icons.check_rounded,
            onPressed: () => ref.read(rideProvider.notifier).complete(),
          ),
        ],
      ],
    );
  }
}

class _PaymentCollectionCard extends ConsumerWidget {
  const _PaymentCollectionCard({required this.ride});

  final RideState ride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ride.paymentMethod.isCash) {
      return InfoCard(
        child: Row(
          children: [
            Icon(Icons.payments_rounded, color: context.colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(
                  'Pay the driver the exact cash fare. The driver records payment only after receiving it.',
                  'Mlipe dereva kiasi halisi cha pesa taslimu. Dereva atarekodi malipo baada ya kupokea pesa.',
                ),
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (ride.paymentRequested) {
      return InfoCard(
        child: Row(
          children: [
            Icon(Icons.phonelink_ring_rounded, color: context.colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(
                  'A payment approval was sent to your phone. Approve it there; this screen updates when payment is confirmed.',
                  'Ombi la malipo limetumwa kwenye simu yako. Lithibitishe huko; skrini hii itasasishwa malipo yakithibitishwa.',
                ),
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return PrimaryButton(
      label: tr(
        'Pay with ${ride.paymentMethod.name}',
        'Lipa kwa ${ride.paymentMethod.name}',
      ),
      icon: Icons.phone_android_rounded,
      isLoading: ride.isSubmitting,
      onPressed: ride.isSubmitting
          ? null
          : () => _requestMobileMoney(context, ref),
    );
  }
}

Future<void> _requestMobileMoney(BuildContext context, WidgetRef ref) async {
  final phone = ref.read(authProvider).currentUser?.phone ?? '';
  final controller = TextEditingController(text: phone);
  final submittedPhone = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Approve payment', 'Thibitisha malipo')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'We will send the mobile-money approval prompt to this number. Check the amount on your phone before approving.',
              'Tutatumia ombi la kuthibitisha malipo kwenye namba hii. Angalia kiasi kwenye simu yako kabla ya kuthibitisha.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: tr('Mobile-money number', 'Namba ya fedha za simu'),
              hintText: '+255712345678',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tr('Cancel', 'Ghairi')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text),
          child: Text(tr('Send prompt', 'Tuma ombi')),
        ),
      ],
    ),
  );
  controller.dispose();
  if (submittedPhone == null || !context.mounted) return;
  final payment = await ref
      .read(rideProvider.notifier)
      .requestPayment(submittedPhone);
  if (!context.mounted || payment == null) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        tr(
          'Payment prompt sent. Approve it on your phone.',
          'Ombi la malipo limetumwa. Lithubitishe kwenye simu yako.',
        ),
      ),
    ),
  );
}

/// Statuses in which the customer can still cancel from the app: the goods
/// have not been loaded yet.
const _cancellableStatuses = <String?>{
  'accepted',
  'heading_to_pickup',
  'arrived',
  'cargo_verified',
};

/// Shows what cancelling costs before the customer commits.
Future<void> _confirmCancelMove(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(rideProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  CancellationPreview? preview;
  try {
    preview = await notifier.cancellationPreview();
  } catch (_) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Could not check the cancellation fee. Try again.',
            'Imeshindikana kuangalia ada ya kughairi. Jaribu tena.',
          ),
        ),
      ),
    );
    return;
  }
  if (preview == null || !context.mounted) return;
  if (!preview.cancellable) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          preview.message ??
              tr(
                'This move can no longer be cancelled in the app.',
                'Safari hii haiwezi tena kughairiwa kwenye programu.',
              ),
        ),
      ),
    );
    return;
  }
  final fee = preview.fee.round();
  final freeUntil = preview.freeUntil?.toLocal();
  final body = fee > 0
      ? tr(
          'Your driver is already assigned, so a cancellation fee of ${preview.currencyCode} ${_tzs.format(fee)} applies.',
          'Dereva wako ameshapangiwa, kwa hiyo ada ya kughairi ya ${preview.currencyCode} ${_tzs.format(fee)} itatozwa.',
        )
      : freeUntil != null
      ? tr(
          'You can cancel for free until ${DateFormat('h:mm a').format(freeUntil)}.',
          'Unaweza kughairi bure hadi ${DateFormat('h:mm a').format(freeUntil)}.',
        )
      : tr(
          'You can cancel this move for free.',
          'Unaweza kughairi safari hii bure.',
        );
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Cancel this move?', 'Ghairi safari hii?')),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(tr('Keep move', 'Endelea na safari')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            fee > 0
                ? tr('Cancel and pay fee', 'Ghairi na ulipe ada')
                : tr('Cancel move', 'Ghairi safari'),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await notifier.cancelSearch();
}

/// Countdown of the driver's free waiting time at the pickup.
class _PickupWaitBanner extends StatefulWidget {
  const _PickupWaitBanner({required this.endsAt});

  final DateTime endsAt;

  @override
  State<_PickupWaitBanner> createState() => _PickupWaitBannerState();
}

class _PickupWaitBannerState extends State<_PickupWaitBanner> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.endsAt.difference(DateTime.now());
    final over = left.isNegative;
    final mm = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    final color = over ? context.colors.error : context.colors.primary;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              over
                  ? tr(
                      'Free waiting is over. Each extra minute is now added to your fare, and the driver may cancel the move. Please meet them now.',
                      'Muda wa kusubiri bure umeisha. Kila dakika ya ziada sasa inaongezwa kwenye nauli yako, na dereva anaweza kughairi safari. Tafadhali mfikie sasa.',
                    )
                  : tr(
                      'Your driver is waiting at the pickup. Free waiting ends in $mm:$ss, then waiting is charged per minute.',
                      'Dereva wako anasubiri mahali pa kuchukua. Kusubiri bure kunaisha baada ya $mm:$ss, kisha kusubiri kunatozwa kwa kila dakika.',
                    ),
              style: TextStyles.caption.copyWith(
                color: context.colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Who receives it?" on the booking sheet.
class _RecipientCard extends ConsumerWidget {
  const _RecipientCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final has = ride.hasRecipient;
    return InkWell(
      onTap: () => _editRecipient(context, ref),
      borderRadius: BorderRadius.circular(18),
      child: InfoCard(
        selected: has,
        child: Row(
          children: [
            Icon(
              has ? Icons.person_pin_circle_rounded : Icons.person_outline,
              color: context.colors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Who receives it?', 'Nani atapokea?'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    has
                        ? '${ride.recipientName} · ${ride.recipientPhone}'
                        : tr(
                            'You. Tap if someone else will receive it.',
                            'Wewe. Gusa kama mtu mwingine atapokea.',
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _editRecipient(BuildContext context, WidgetRef ref) async {
  final ride = ref.read(rideProvider);
  final result = await showDialog<({String name, String phone})>(
    context: context,
    builder: (_) => _RecipientDialog(
      initialName: ride.recipientName ?? '',
      initialPhone: ride.recipientPhone ?? '',
    ),
  );
  if (result == null) return;
  ref
      .read(rideProvider.notifier)
      .setRecipient(name: result.name, phone: result.phone);
}

class _RecipientDialog extends StatefulWidget {
  const _RecipientDialog({
    required this.initialName,
    required this.initialPhone,
  });

  final String initialName;
  final String initialPhone;

  @override
  State<_RecipientDialog> createState() => _RecipientDialogState();
}

class _RecipientDialogState extends State<_RecipientDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  late final _phone = TextEditingController(
    text: widget.initialPhone.isEmpty
        ? ''
        : formatPhoneInternational(widget.initialPhone),
  );

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// Checked against the country's plan; must be a mobile to get the SMS.
  PhoneCheck get _phoneCheck => checkPhone(_phone.text);

  bool get _valid => _name.text.trim().isNotEmpty && _phoneCheck.isValid;

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    return Dialog(
      // Narrow side margins, like the parcel dialog.
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(26),
          boxShadow: AppColors.cardShadow,
        ),
        child: SingleChildScrollView(
          // Scrolls when the keyboard leaves little room for the fields.
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: AppColors.cardShadow,
                    ),
                    child: const Icon(
                      Icons.person_pin_circle_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Who receives it?', 'Nani atapokea?'),
                          style: TextStyles.title,
                        ),
                        Text(
                          tr(
                            'Gets a tracking link and the delivery code by SMS',
                            'Atapata kiungo cha kufuatilia na msimbo wa kufikisha kwa SMS',
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: tr('Recipient name', 'Jina la mpokeaji'),
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    PhoneNumberField(
                      controller: _phone,
                      label: tr('Recipient mobile', 'Simu ya mpokeaji'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 20),
                    PrimaryButton(
                      label: tr('Save recipient', 'Hifadhi mpokeaji'),
                      icon: Icons.check_rounded,
                      onPressed: valid
                          ? () => Navigator.of(context).pop((
                              name: _name.text.trim(),
                              phone: _phoneCheck.e164!,
                            ))
                          : null,
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () =>
                          Navigator.of(context).pop((name: '', phone: '')),
                      child: Text(
                        tr('I\'m receiving it myself', 'Nitapokea mwenyewe'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DoneView extends ConsumerWidget {
  const _DoneView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: context.colors.secondary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.check_rounded,
            color: context.colors.secondary,
            size: 38,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          tr('Delivered', 'Imefikishwa'),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        Text(
          '${ride.pickup?.name ?? ride.pickupAddress ?? ''} to ${ride.destination?.name ?? ride.destinationAddress ?? ''}',
          textAlign: TextAlign.center,
          style: TextStyles.body.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        if (ride.jobId != null) ...[
          const SizedBox(height: 14),
          MoveRatingCard(jobId: ride.jobId!, driverName: ride.driver?.name),
        ],
        const SizedBox(height: 12),
        PrimaryButton(
          label: tr('Book another move', 'Agiza safari nyingine'),
          onPressed: () => ref.read(rideProvider.notifier).reset(),
        ),
      ],
    );
  }
}

/// Extra stops between pickup and destination. Each one adds the plan's
/// extra-stop fee and its route distance to the price.
class _StopsEditor extends ConsumerWidget {
  const _StopsEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final notifier = ref.read(rideProvider.notifier);
    final canAdd = ride.stops.length < RideNotifier.maxStops;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, stop) in ride.stops.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InfoCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: context.colors.secondaryContainer,
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      stop.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Remove stop', 'Ondoa kituo'),
                    onPressed: () => notifier.removeStop(index),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ),
        if (canAdd)
          TextButton.icon(
            onPressed: () => showAddressSuggestionSheet(
              context: context,
              title: tr('Add a stop', 'Ongeza kituo'),
              hintText: tr('Search stop location', 'Tafuta mahali pa kituo'),
              onSelected: notifier.addStop,
            ),
            icon: const Icon(Icons.add_location_alt_rounded, size: 20),
            label: Text(
              ride.stops.isEmpty
                  ? tr('Add a stop on the way', 'Ongeza kituo njiani')
                  : tr('Add another stop', 'Ongeza kituo kingine'),
            ),
          ),
      ],
    );
  }
}

/// Optional services that change the price: loading help, equipment and a
/// promo code.
class _ExtrasCard extends ConsumerWidget {
  const _ExtrasCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider);
    final notifier = ref.read(rideProvider.notifier);
    final equipmentAsync = ref.watch(rideEquipmentProvider);
    final captionStyle = TextStyles.caption.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Extras', 'Huduma za ziada'),
            style: TextStyles.title.copyWith(fontSize: 15),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: ride.loadingHelp,
            onChanged: notifier.setLoadingHelp,
            title: Text(tr('Driver helps load', 'Dereva asaidie kupakia')),
            subtitle: Text(
              tr('At the pickup', 'Mahali pa kuchukua'),
              style: captionStyle,
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: ride.unloadingHelp,
            onChanged: notifier.setUnloadingHelp,
            title: Text(tr('Driver helps unload', 'Dereva asaidie kushusha')),
            subtitle: Text(
              tr('At the destination', 'Unakoenda'),
              style: captionStyle,
            ),
          ),
          equipmentAsync.maybeWhen(
            data: (equipment) => equipment.isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      Text(
                        tr('Equipment needed', 'Vifaa vinavyohitajika'),
                        style: TextStyles.caption.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final item in equipment)
                            FilterChip(
                              label: Text(item.name),
                              tooltip: item.description,
                              selected: ride.equipmentIds.contains(item.id),
                              onSelected: (_) =>
                                  notifier.toggleEquipment(item.id),
                            ),
                        ],
                      ),
                      if (ride.equipmentIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            tr(
                              'Only drivers whose vehicle carries this will be offered your move.',
                              'Ni madereva tu ambao magari yao yana vifaa hivi watakaopewa safari yako.',
                            ),
                            style: captionStyle,
                          ),
                        ),
                    ],
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
          const SizedBox(height: 10),
          const _PromoField(),
        ],
      ),
    );
  }
}

class _PromoField extends ConsumerStatefulWidget {
  const _PromoField();

  @override
  ConsumerState<_PromoField> createState() => _PromoFieldState();
}

class _PromoFieldState extends ConsumerState<_PromoField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(rideProvider);
    final notifier = ref.read(rideProvider.notifier);
    final applied = ride.promoCode;
    final captionStyle = TextStyles.caption.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    if (applied != null) {
      final discount = ride.quote?.promoDiscount ?? 0;
      return Row(
        children: [
          Icon(
            Icons.local_offer_rounded,
            size: 18,
            color: context.colors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              discount > 0
                  ? tr(
                      '$applied · −TZS ${_tzs.format(discount.round())}',
                      '$applied · −TZS ${_tzs.format(discount.round())}',
                    )
                  : applied,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          TextButton(
            onPressed: () {
              _controller.clear();
              notifier.removePromoCode();
            },
            child: Text(tr('Remove', 'Ondoa')),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: () => context.push('/promotions'),
              icon: const Icon(Icons.local_offer_outlined, size: 18),
              label: Text(tr('Browse offers', 'Tazama ofa')),
            ),
            const Spacer(),
            Expanded(
              child: TextField(
                controller: _controller,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: notifier.applyPromoCode,
                decoration: InputDecoration(
                  hintText: tr('Promo code', 'Msimbo wa punguzo'),
                  prefixIcon: const Icon(Icons.local_offer_outlined, size: 18),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => notifier.applyPromoCode(_controller.text),
              child: Text(tr('Apply', 'Tumia')),
            ),
          ],
        ),
        if (ride.promoError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              ride.promoError!,
              style: captionStyle.copyWith(color: context.colors.error),
            ),
          ),
      ],
    );
  }
}

/// The parts of the quote the customer chose: stops, help, equipment, promo.
class _QuoteExtras extends StatelessWidget {
  const _QuoteExtras({required this.quote});

  final QuoteSnapshot quote;

  @override
  Widget build(BuildContext context) {
    final lines = <(String, double)>[
      if (quote.multiStopCharge > 0)
        (tr('Extra stops', 'Vituo vya ziada'), quote.multiStopCharge),
      if (quote.loadingCharge > 0)
        (tr('Loading help', 'Msaada wa kupakia'), quote.loadingCharge),
      if (quote.unloadingCharge > 0)
        (tr('Unloading help', 'Msaada wa kushusha'), quote.unloadingCharge),
      if (quote.equipmentCharge > 0)
        (tr('Equipment', 'Vifaa'), quote.equipmentCharge),
      if (quote.promoDiscount > 0)
        (
          tr(
            'Promo ${quote.promoCode ?? ''}',
            'Punguzo ${quote.promoCode ?? ''}',
          ).trim(),
          -quote.promoDiscount,
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    final style = TextStyles.caption.copyWith(
      color: context.colors.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          for (final (label, amount) in lines)
            Row(
              children: [
                Expanded(child: Text(label, style: style)),
                Text(
                  '${amount < 0 ? '−' : '+'}TZS ${_tzs.format(amount.abs().round())}',
                  style: style.copyWith(
                    color: amount < 0 ? context.colors.primary : null,
                  ),
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              tr(
                'Extras are before VAT and time or area pricing.',
                'Huduma za ziada ni kabla ya VAT na bei za muda au eneo.',
              ),
              style: TextStyles.caption.copyWith(
                fontSize: 10,
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
