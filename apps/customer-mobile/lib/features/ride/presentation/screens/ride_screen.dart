import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/models/user_location.dart';
import '../../../../shared/providers/location_provider.dart';
import '../../../services/providers/service_booking_provider.dart';
import '../../providers/ride_provider.dart';
import '../widgets/ride_sheet.dart';
import '../widgets/shiny_map_view.dart';

/// Bolt-style single-screen: map fills the screen, everything else
/// (search, vehicles, quote, searching, tracking, done) lives in one
/// draggable glass sheet. No more /booking -> /quote -> /matching pushes.
class RideScreen extends ConsumerStatefulWidget {
  const RideScreen({super.key});

  @override
  ConsumerState<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends ConsumerState<RideScreen> {
  final GlobalKey<ShinyMapViewState> _mapKey = GlobalKey<ShinyMapViewState>();
  String? _handledJobId;
  String? _handledPromoCode;

  /// Opening size once a route is being built (vehicles, tracking…).
  static const _activeSheetExtent = 0.52;

  /// How far the sheet is open (fraction of the screen), updated once a drag
  /// settles so the map is not re-padded on every frame. Null until the
  /// user drags: then the stage's opening size applies.
  double? _sheetExtent;
  bool? _wasIdle;
  bool? _hadService;

  /// On the idle home screen the sheet opens just tall enough for the
  /// greeting and the pickup/destination fields, leaving the rest to the map.
  double _idleSheetExtent(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // extendBody in MainScaffold puts the bottom nav height in this padding.
    final bottom = MediaQuery.paddingOf(context).bottom;
    final content = idleSheetContentHeight(MediaQuery.textScalerOf(context));
    return ((content + bottom) / height).clamp(0.12, 0.6);
  }

  /// The idle sheet with a service chosen also shows that service's few
  /// questions, so it opens taller.
  static const _serviceSheetExtent = 0.66;

  double _openingExtent(BuildContext context, bool idle, bool withService) {
    if (!idle) return _activeSheetExtent;
    final base = _idleSheetExtent(context);
    return withService && base < _serviceSheetExtent
        ? _serviceSheetExtent
        : base;
  }

  Timer? _sheetSettle;

  bool _onSheetMoved(DraggableScrollableNotification notification) {
    final extent = notification.extent;
    _sheetSettle?.cancel();
    _sheetSettle = Timer(const Duration(milliseconds: 180), () {
      if (mounted && (extent - (_sheetExtent ?? -1)).abs() > 0.01) {
        setState(() => _sheetExtent = extent);
      }
    });
    return false;
  }

  /// The part of the map hidden by the top bar and the sheet. The map fits
  /// the route into what is left, so it is never drawn under the sheet.
  EdgeInsets _mapPadding(BuildContext context, double extent) {
    final height = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top + 64;
    // With the sheet almost full screen there is no useful map left; keep
    // the route in the top strip rather than squeezing it to nothing.
    final bottom = (height * extent).clamp(0.0, height * 0.62);
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  @override
  void dispose() {
    _sheetSettle?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A notification tap passes the job id in the query string (handled in
      // didChangeDependencies); otherwise restore an in-flight move.
      if (_handledJobId == null) {
        unawaited(ref.read(rideProvider.notifier).resumeActiveJob());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final query = GoRouterState.of(context).uri.queryParameters;
    final jobId = query['jobId'];
    if (jobId != null && jobId.isNotEmpty && jobId != _handledJobId) {
      _handledJobId = jobId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(ref.read(rideProvider.notifier).loadJob(jobId));
      });
    }
    final promoCode = query['promo']?.trim().toUpperCase();
    if (promoCode != null &&
        promoCode.isNotEmpty &&
        promoCode != _handledPromoCode) {
      _handledPromoCode = promoCode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(rideProvider.notifier).applyPromoCode(promoCode);
      });
    }
  }

  Future<void> _goToMyLocation() async {
    final location = await ref.read(currentLocationProvider.notifier).refresh();
    if (!mounted) return;
    if (location == null) {
      final state = ref.read(currentLocationProvider);
      final notifier = ref.read(currentLocationProvider.notifier);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.message ??
                tr(
                  'Your location is unavailable right now.',
                  'Mahali ulipo hapatikani kwa sasa.',
                ),
          ),
          action: state.needsSettings
              ? SnackBarAction(
                  label: tr('Settings', 'Mipangilio'),
                  onPressed: () {
                    if (state.status == LocationStatus.serviceDisabled) {
                      notifier.openLocationSettings();
                    } else {
                      notifier.openAppSettings();
                    }
                  },
                )
              : null,
        ),
      );
      return;
    }
    await _mapKey.currentState?.moveTo(location.latitude, location.longitude);
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(rideProvider);
    final idle = ride.stage == RideStage.idle;
    final service = ref.watch(serviceBookingProvider)?.service;
    final withService = service != null;
    if (_wasIdle != idle || _hadService != withService) {
      // Stage group or service changed: the sheet is rebuilt at its new
      // opening size.
      _wasIdle = idle;
      _hadService = withService;
      _sheetExtent = null;
    }
    final opening = _openingExtent(context, idle, withService);
    final extent = _sheetExtent ?? opening;

    final notifier = ref.read(rideProvider.notifier);
    return PopScope(
      // While a request is being filled in, Back clears it instead of
      // leaving the app.
      canPop: !notifier.hasDraft,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !notifier.hasDraft) return;
        if (await confirmDiscardDraft(context, ref.read(rideProvider))) {
          notifier.discardDraft();
        }
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        body: NotificationListener<DraggableScrollableNotification>(
          onNotification: _onSheetMoved,
          child: Stack(
            children: [
              // 1. Full-screen shiny map, padded so the route is framed in the
              // part the sheet does not cover.
              Positioned.fill(
                child: ShinyMapView(
                  key: _mapKey,
                  state: ride,
                  mapPadding: _mapPadding(context, extent),
                ),
              ),

              // 2. Top floating actions: promotions + notifications. Kept minimal
              // so the map stays readable; profile lives in the bottom nav.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(
                      children: [
                        const Spacer(),
                        _RoundIcon(
                          icon: Icons.local_offer_outlined,
                          tooltip: tr('Promotions', 'Ofa'),
                          onTap: () => context.push('/promotions'),
                        ),
                        const SizedBox(width: 10),
                        _RoundIcon(
                          icon: Icons.notifications_none_rounded,
                          tooltip: tr('Notifications', 'Arifa'),
                          onTap: () => context.push('/settings/notifications'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 3. Map side controls — pinned near the top so the sheet
              // and bottom nav can never cover them.
              Positioned(
                right: 16,
                top: 132,
                child: Column(
                  children: [
                    _RoundIcon(
                      icon: Icons.my_location_rounded,
                      tooltip: tr('My location', 'Mahali nilipo'),
                      onTap: _goToMyLocation,
                    ),
                    const SizedBox(height: 10),
                    _RoundIcon(
                      icon: Icons.swap_vert_rounded,
                      tooltip: tr(
                        'Swap pickup and destination',
                        'Badilisha mahali',
                      ),
                      onTap: () => ref.read(rideProvider.notifier).swap(),
                    ),
                  ],
                ),
              ),

              // 4. Draggable glass sheet — the whole funnel lives here.
              // No explicit controller: lets Flutter own the sheet lifecycle
              // and avoids "controller is already attached" crashes on rebuilds.
              DraggableScrollableSheet(
                // New key per stage group so the sheet reopens at that
                // group's size (small on idle, larger once routing).
                key: ValueKey<(bool, bool)>((idle, withService)),
                initialChildSize: opening,
                minChildSize: idle ? _idleSheetExtent(context) : 0.32,
                maxChildSize: 0.92,
                snap: true,
                // A snap point must sit above the minimum; on small screens or
                // with large text the idle sheet can already be taller.
                snapSizes: idle && _idleSheetExtent(context) < opening - 0.02
                    ? [opening]
                    : opening < _activeSheetExtent - 0.02
                    ? const [_activeSheetExtent]
                    : const [],
                builder: (context, scrollController) => Container(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(8),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A111827),
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: RideSheetBody(scrollController: scrollController),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Square floating map button with a small radius.
class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: context.colors.surface,
      elevation: 2,
      shadowColor: const Color(0x33111827),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox.square(
          dimension: 48,
          child: Icon(icon, size: 22, color: context.colors.onSurface),
        ),
      ),
    ),
  );
}
