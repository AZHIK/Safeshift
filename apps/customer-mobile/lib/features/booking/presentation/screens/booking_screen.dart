import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/config/env_config.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/sheets/address_suggestion_sheet.dart';
import '../../../../shared/models/ride_place.dart';
import '../../../ride/providers/ride_provider.dart';
import '../../providers/booking_provider.dart';

/// Supabase project URL used to resolve the icons the catalogue serves.
final _iconBaseUrl = EnvConfig.current.supabaseUrl;

class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key});

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  RidePlace? _pickup;
  RidePlace? _destination;
  CargoTypeOption? _cargo;
  VehicleTypeOption? _vehicle;
  DateTime? _scheduledTime;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(bookingProvider);
    _pickup = draft?.pickup;
    _destination = draft?.destination;
    _cargo = draft?.cargoCategory;
    _vehicle = draft?.vehicleClass;
    _scheduledTime = draft?.scheduledTime;
  }

  Future<void> _chooseAddress({required bool pickup}) async {
    await showAddressSuggestionSheet(
      context: context,
      title: pickup
          ? tr('Choose pickup', 'Chagua mahali pa kuchukua')
          : tr('Choose destination', 'Chagua unakoenda'),
      hintText: pickup
          ? tr('Search pickup location', 'Tafuta mahali pa kuchukua')
          : tr('Search destination', 'Tafuta unakoenda'),
      onSelected: (location) => setState(() {
        if (pickup) {
          _pickup = location;
        } else {
          _destination = location;
        }
      }),
    );
  }

  Future<void> _chooseSchedule() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSizes.lg,
            0,
            AppSizes.lg,
            AppSizes.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                title: Text(tr('Now', 'Sasa')),
                leading: const Icon(Icons.bolt_rounded),
                onTap: () => Navigator.pop(context, 'now'),
              ),
              ListTile(
                title: Text(tr('In 1 hour', 'Baada ya saa 1')),
                leading: const Icon(Icons.schedule_rounded),
                onTap: () => Navigator.pop(context, 'hour'),
              ),
              ListTile(
                title: Text(tr('Custom time', 'Chagua muda')),
                leading: const Icon(Icons.calendar_month_rounded),
                onTap: () => Navigator.pop(context, 'custom'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'custom') {
      final date = await showDatePicker(
        context: context,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 90)),
        initialDate: DateTime.now(),
      );
      if (!mounted || date == null) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );
      if (!mounted || time == null) return;
      setState(
        () => _scheduledTime = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    } else {
      setState(
        () => _scheduledTime = choice == 'hour'
            ? DateTime.now().add(const Duration(hours: 1))
            : DateTime.now(),
      );
    }
  }

  void _getQuote() {
    final pickup = _pickup;
    final destination = _destination;
    final vehicle = _vehicle;
    if (pickup == null || destination == null || vehicle == null) return;
    ref
        .read(bookingProvider.notifier)
        .save(
          BookingDraft(
            pickup: pickup,
            destination: destination,
            cargoCategory: _cargo,
            vehicleClass: vehicle,
            scheduledTime: _scheduledTime,
          ),
        );
    context.push('/quote');
  }

  @override
  Widget build(BuildContext context) {
    final vehiclesAsync = ref.watch(rideVehicleTypesProvider);
    final cargoAsync = ref.watch(rideCargoTypesProvider);
    vehiclesAsync.whenData((vehicles) {
      if (_vehicle == null && vehicles.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _vehicle == null) {
            setState(
              () =>
                  _vehicle = vehicles.length > 1 ? vehicles[1] : vehicles.first,
            );
          }
        });
      }
    });
    final canContinue =
        _pickup != null && _destination != null && _vehicle != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New Booking', 'Agizo Jipya')),
        leading: BackButton(onPressed: () => context.pop()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSizes.lg,
          AppSizes.sm,
          AppSizes.lg,
          AppSizes.xl,
        ),
        children: <Widget>[
          _SectionTitle(
            title: tr('Where are we going?', 'Tunaenda wapi?'),
            subtitle: tr(
              'Choose your pickup and destination.',
              'Chagua mahali pa kuchukua na unakoenda.',
            ),
          ),
          const SizedBox(height: AppSizes.md),
          _AddressCard(
            label: tr('Pickup address', 'Anwani ya kuchukua'),
            location: _pickup,
            icon: Icons.trip_origin_rounded,
            color: context.colors.secondary,
            onTap: () => _chooseAddress(pickup: true),
          ),
          const SizedBox(height: AppSizes.sm),
          _AddressCard(
            label: tr('Destination', 'Unakoenda'),
            location: _destination,
            icon: Icons.location_on_rounded,
            color: context.colors.error,
            onTap: () => _chooseAddress(pickup: false),
          ),
          const SizedBox(height: AppSizes.lg),
          _SectionTitle(
            title: tr('What are you moving?', 'Unahamisha nini?'),
            subtitle: tr(
              'Choose the closest cargo type.',
              'Chagua aina ya mzigo inayokaribia zaidi.',
            ),
          ),
          const SizedBox(height: AppSizes.md),
          cargoAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => Text(
              tr(
                'Could not load cargo types.',
                'Imeshindikana kupakia aina za mizigo.',
              ),
            ),
            data: (categories) => categories.isEmpty
                ? const CatalogEmptyNotice(kind: CatalogKind.cargo)
                : SizedBox(
                    height: 42,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: AppSizes.sm),
                      itemBuilder: (context, index) {
                        final category = categories[index];
                        final selected = category.id == _cargo?.id;
                        return ChoiceChip(
                          avatar: CatalogIcon(
                            iconUrl: category.iconUrl,
                            supabaseUrl: _iconBaseUrl,
                            fallbackIcon: Icons.category_rounded,
                            size: 17,
                            color: selected
                                ? context.colors.onPrimary
                                : context.colors.onSurfaceVariant,
                          ),
                          label: Text(category.name),
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: context.colors.primary,
                          labelStyle: TextStyle(
                            color: selected
                                ? context.colors.onPrimary
                                : context.colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => setState(() => _cargo = category),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: AppSizes.lg),
          _SectionTitle(
            title: tr('Choose a vehicle', 'Chagua gari'),
            subtitle: tr(
              'Pick a size that fits your load.',
              'Chagua ukubwa unaotosha mzigo wako.',
            ),
          ),
          const SizedBox(height: AppSizes.md),
          vehiclesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Text(
              tr(
                'Could not load vehicle types.',
                'Imeshindikana kupakia aina za magari.',
              ),
            ),
            data: (vehicles) => vehicles.isEmpty
                ? const CatalogEmptyNotice(kind: CatalogKind.vehicles)
                : Column(
                    children: [
                      for (final vehicle in vehicles) ...<Widget>[
                        _VehicleOption(
                          vehicle: vehicle,
                          selected: _vehicle?.id == vehicle.id,
                          onTap: () => setState(() => _vehicle = vehicle),
                        ),
                        const SizedBox(height: AppSizes.sm),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: AppSizes.md),
          InkWell(
            onTap: _chooseSchedule,
            borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            child: InfoCard(
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.calendar_month_outlined,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: AppSizes.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('Schedule your move', 'Panga safari yako'),
                          style: TextStyles.title,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _scheduledTime == null
                              ? tr('As soon as possible', 'Haraka iwezekanavyo')
                              : DateFormat('EEE, d MMM · h:mm a')
                                    .format(_scheduledTime!),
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
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSizes.lg,
            AppSizes.sm,
            AppSizes.lg,
            AppSizes.md,
          ),
          child: PrimaryButton(
            label: tr('Get Quote', 'Pata Bei'),
            onPressed: canContinue ? _getQuote : null,
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(title, style: TextStyles.title),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: TextStyles.caption.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({
    required this.label,
    required this.location,
    required this.icon,
    required this.color,
    required this.onTap,
  });
  final String label;
  final RidePlace? location;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: InfoCard(
      child: Row(
        children: <Widget>[
          Icon(icon, color: color, size: 24),
          const SizedBox(width: AppSizes.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyles.caption.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  location?.name ?? tr('Select a location', 'Chagua mahali'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.title.copyWith(
                    color: location == null
                        ? context.colors.onSurfaceVariant
                        : context.colors.onSurface,
                    fontSize: 12,
                  ),
                ),
                if (location != null)
                  Text(
                    location!.district,
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Icon(
            Icons.search_rounded,
            color: context.colors.onSurfaceVariant,
            size: 20,
          ),
        ],
      ),
    ),
  );
}

class _VehicleOption extends StatelessWidget {
  const _VehicleOption({
    required this.vehicle,
    required this.selected,
    required this.onTap,
  });
  final VehicleTypeOption vehicle;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: selected
            ? context.colors.primary.withValues(alpha: 0.07)
            : context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? context.colors.primary
              : context.colors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 66,
            height: 44,
            decoration: BoxDecoration(
              color: selected
                  ? context.colors.primary.withValues(alpha: 0.14)
                  : Theme.of(context).scaffoldBackgroundColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: CatalogIcon(
              iconUrl: vehicle.iconUrl,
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
                Text(vehicle.name, style: TextStyles.title),
                Text(
                  vehicle.capacityLabel,
                  style: TextStyles.caption.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                if (vehicle.description.isNotEmpty)
                  Text(
                    vehicle.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyles.caption.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSizes.sm),
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_off_rounded,
            color: selected
                ? context.colors.primary
                : context.colors.onSurfaceVariant,
            size: 20,
          ),
        ],
      ),
    ),
  );
}
