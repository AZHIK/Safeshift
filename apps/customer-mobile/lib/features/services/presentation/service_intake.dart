import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr, SafeShiftRadii;

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../ride/providers/ride_provider.dart';
import '../domain/service_booking.dart';
import '../providers/service_booking_provider.dart';

/// The main tiles on the home sheet. Tuma and Pokea mkoani are left out
/// until they can be connected to the bus companies' systems.
/// tile and are switched inside its panel.
enum ServiceTile { kuhama, afterShopping, delivery }

extension ServiceTileView on ServiceTile {
  String get label => switch (this) {
    ServiceTile.kuhama => tr('Moving', 'Kuhama'),
    ServiceTile.afterShopping => tr('Shopping', 'Sokoni'),
    ServiceTile.delivery => tr('Delivery', 'Delivery'),
  };

  IconData get icon => switch (this) {
    ServiceTile.kuhama => SafeShiftService.kuhama.icon,
    ServiceTile.afterShopping => SafeShiftService.afterShopping.icon,
    ServiceTile.delivery => SafeShiftService.delivery.icon,
  };

  /// The service a tap on this tile starts with.
  SafeShiftService get firstService => switch (this) {
    ServiceTile.kuhama => SafeShiftService.kuhama,
    ServiceTile.afterShopping => SafeShiftService.afterShopping,
    ServiceTile.delivery => SafeShiftService.delivery,
  };

  bool matches(SafeShiftService? service) => switch (this) {
    ServiceTile.kuhama => service == SafeShiftService.kuhama,
    ServiceTile.afterShopping => service == SafeShiftService.afterShopping,
    ServiceTile.delivery => service == SafeShiftService.delivery,
  };
}

/// Fixed height of [ServiceTiles], so the idle sheet can open exactly tall
/// enough to show it.
const double kServiceTilesHeight = 82;

/// Picks [tile]'s service, or removes it when it is already chosen. Nothing
/// opens: its few details appear in [ServiceDetailsPanel] on the same sheet.
void toggleService(WidgetRef ref, ServiceTile tile) {
  final current = ref.read(serviceBookingProvider);
  _leave(ref, current?.service);
  if (tile.matches(current?.service)) {
    ref.read(serviceBookingProvider.notifier).clear();
  } else {
    final service = tile.firstService;
    ref
        .read(serviceBookingProvider.notifier)
        .select(
          ServiceBooking(
            service: service,
            details: service == SafeShiftService.kuhama
                ? const {'move_kind': 'house'}
                : const {},
          ),
        );
    if (service == SafeShiftService.kuhama) {
      // A move always comes with loading and unloading help. The customer
      // moves their own household, so no cargo type and no other receiver
      // are asked: clear any picked before.
      ref.read(rideProvider.notifier)
        ..setLoadingHelp(true)
        ..setUnloadingHelp(true)
        ..clearCargo()
        ..setRecipient();
    }
  }
  ref.read(rideProvider.notifier).serviceChanged();
}

/// Undoes what [service] set on the ride when another one replaces it.
void _leave(WidgetRef ref, SafeShiftService? service) {
  final ride = ref.read(rideProvider.notifier);
  switch (service) {
    case SafeShiftService.kuhama:
      ride
        ..setLoadingHelp(false)
        ..setUnloadingHelp(false);
    case SafeShiftService.delivery:
      ride.setRecipient();
    case _:
      break;
  }
}

/// The row of main services on the home sheet.
class ServiceTiles extends ConsumerWidget {
  const ServiceTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(serviceBookingProvider)?.service;
    return SizedBox(
      height: kServiceTilesHeight,
      child: Row(
        children: [
          for (final tile in ServiceTile.values) ...[
            if (tile != ServiceTile.values.first) const SizedBox(width: 8),
            Expanded(
              child: _Tile(
                tile: tile,
                selected: tile.matches(selected),
                onTap: () => toggleService(ref, tile),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.tile,
    required this.selected,
    required this.onTap,
  });

  final ServiceTile tile;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: tile.label,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(SafeShiftRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  tile.icon,
                  size: 28,
                  color: selected ? colors.onPrimaryContainer : colors.primary,
                ),
                const SizedBox(height: 6),
                // Shrinks a long label rather than cut it.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    tile.label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyles.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The chosen service's few questions, shown right on the booking sheet.
/// With [showHeader] it also names the service and offers to remove it
/// (the route stage, where the tiles are no longer visible).
class ServiceDetailsPanel extends ConsumerWidget {
  const ServiceDetailsPanel({super.key, this.showHeader = false});

  final bool showHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booking = ref.watch(serviceBookingProvider);
    if (booking == null) return const SizedBox.shrink();
    final colors = context.colors;
    final tile = ServiceTile.values.firstWhere(
      (t) => t.matches(booking.service),
    );
    final fields = switch (tile) {
      ServiceTile.kuhama => const _KuhamaFields(),
      ServiceTile.afterShopping => const _ShoppingFields(),
      ServiceTile.delivery => const _DeliveryFields(),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader)
              Row(
                children: [
                  Icon(tile.icon, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tile.label,
                      style: TextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Remove service', 'Ondoa huduma'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => toggleService(ref, tile),
                  ),
                ],
              )
            else
              const SizedBox(height: 4),
            fields,
          ],
        ),
      ),
    );
  }
}

void _setDetail(WidgetRef ref, String key, Object? value) {
  ref.read(serviceBookingProvider.notifier).setDetail(key, value);
  ref.read(rideProvider.notifier).serviceChanged();
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 6),
    child: Text(
      text,
      style: TextStyles.caption.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// A text field bound to one service detail.
class _DetailField extends ConsumerStatefulWidget {
  const _DetailField({
    required this.detail,
    required this.label,
    this.phone = false,
    this.onChanged,
  });

  final String detail;
  final String label;
  final bool phone;
  final ValueChanged<String>? onChanged;

  @override
  ConsumerState<_DetailField> createState() => _DetailFieldState();
}

class _DetailFieldState extends ConsumerState<_DetailField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final value = ref.read(serviceBookingProvider)?.details[widget.detail];
    _controller = TextEditingController(text: value is String ? value : '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        controller: _controller,
        keyboardType: widget.phone ? TextInputType.phone : TextInputType.text,
        textCapitalization: widget.phone
            ? TextCapitalization.none
            : TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (raw) {
          _setDetail(
            ref,
            widget.detail,
            widget.phone ? normalisePhone(raw) : raw,
          );
          widget.onChanged?.call(raw);
        },
      ),
    );
  }
}

// --- Kuhama: nyumba au ofisi, ukubwa gani, lini ------------------------------

class _KuhamaFields extends ConsumerWidget {
  const _KuhamaFields();

  Future<void> _pickWhen(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final current = ref.read(rideProvider).scheduledAt?.toLocal();
    final earliest = now.add(kMoveLeadTime);
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime(earliest.year, earliest.month, earliest.day),
      lastDate: now.add(const Duration(days: 60)),
      initialDate: current != null && current.isAfter(earliest)
          ? current
          : earliest,
      helpText: tr('Moving day', 'Siku ya kuhama'),
    );
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: current != null
          ? TimeOfDay.fromDateTime(current)
          : const TimeOfDay(hour: 8, minute: 0),
      helpText: tr('Start time', 'Muda wa kuanza'),
    );
    if (time == null) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    // A time too soon still shows; the panel explains the 2-hour rule.
    ref.read(rideProvider.notifier).setScheduledAt(at);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booking = ref.watch(serviceBookingProvider)!;
    final at = ref.watch(rideProvider.select((r) => r.scheduledAt))?.toLocal();
    final kind = booking.details['move_kind'] as String? ?? 'house';
    final size = booking.details['move_size'];
    final sizes = kind == 'office' ? officeSizes : houseSizes;
    final tooSoon =
        at != null && !at.isAfter(DateTime.now().add(kMoveLeadTime));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'house',
                icon: const Icon(Icons.home_rounded),
                label: Text(tr('House', 'Nyumba')),
              ),
              ButtonSegment(
                value: 'office',
                icon: const Icon(Icons.business_rounded),
                label: Text(tr('Office', 'Ofisi')),
              ),
            ],
            selected: {kind},
            onSelectionChanged: (value) {
              ref.read(serviceBookingProvider.notifier)
                ..setDetail('move_kind', value.first)
                ..setDetail('move_size', null);
              ref.read(rideProvider.notifier).serviceChanged();
            },
          ),
        ),
        _Label(tr('How big?', 'Ukubwa gani?')),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in sizes)
              ChoiceChip(
                label: Text(moveSizeLabel(option)),
                selected: size == option,
                onSelected: (_) => _setDetail(ref, 'move_size', option),
              ),
          ],
        ),
        _Label(tr('When?', 'Lini?')),
        OutlinedButton.icon(
          onPressed: () => _pickWhen(context, ref),
          icon: const Icon(Icons.event_rounded),
          label: Text(
            at == null
                ? tr('Choose day and time', 'Chagua siku na muda')
                : DateFormat('EEE d MMM, HH:mm').format(at),
          ),
        ),
        if (tooSoon)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr(
                'Book a move at least 2 hours ahead.',
                'Panga kuhama angalau saa 2 kabla.',
              ),
              style: TextStyles.caption.copyWith(color: context.colors.error),
            ),
          ),
      ],
    );
  }
}

// --- Sokoni: no questions, just where from and where to ---------------------

class _ShoppingFields extends StatelessWidget {
  const _ShoppingFields();

  @override
  Widget build(BuildContext context) => Text(
    tr(
      'Set the market or shop as pickup and your home as the destination.',
      'Weka soko au duka kama mahali pa kuchukua, na nyumbani kama unakopeleka.',
    ),
    style: TextStyles.caption.copyWith(color: context.colors.onSurfaceVariant),
  );
}

// --- Delivery: who is receiving it ------------------------------------------

class _DeliveryFields extends ConsumerWidget {
  const _DeliveryFields();

  void _syncRecipient(WidgetRef ref) {
    final details = ref.read(serviceBookingProvider)?.details ?? const {};
    ref
        .read(rideProvider.notifier)
        .setRecipient(
          name: details['recipient_name'] as String?,
          phone: details['recipient_phone'] as String?,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        _DetailField(
          detail: 'recipient_name',
          label: tr("Customer's name", 'Jina la mteja'),
          onChanged: (_) => _syncRecipient(ref),
        ),
        _DetailField(
          detail: 'recipient_phone',
          label: tr("Customer's phone", 'Simu ya mteja'),
          phone: true,
          onChanged: (_) => _syncRecipient(ref),
        ),
      ],
    );
  }
}
