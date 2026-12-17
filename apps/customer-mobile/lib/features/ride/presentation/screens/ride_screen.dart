import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/cards/glass_card.dart';
import '../../../../shared/models/user_location.dart';
import '../../../../shared/providers/location_provider.dart';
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

  static const _initialSheetExtent = 0.52;

  /// How far the sheet is open (fraction of the screen), updated once a drag
  /// settles so the map is not re-padded on every frame.
  double _sheetExtent = _initialSheetExtent;
  Timer? _sheetSettle;

  bool _onSheetMoved(DraggableScrollableNotification notification) {
    final extent = notification.extent;
    _sheetSettle?.cancel();
    _sheetSettle = Timer(const Duration(milliseconds: 180), () {
      if (mounted && (extent - _sheetExtent).abs() > 0.01) {
        setState(() => _sheetExtent = extent);
      }
    });
    return false;
  }

  /// The part of the map hidden by the top bar and the sheet. The map fits
  /// the route into what is left, so it is never drawn under the sheet.
  EdgeInsets _mapPadding(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top + 64;
    // With the sheet almost full screen there is no useful map left; keep
    // the route in the top strip rather than squeezing it to nothing.
    final bottom = (height * _sheetExtent).clamp(0.0, height * 0.62);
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

    return Scaffold(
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
                mapPadding: _mapPadding(context),
              ),
            ),

            // 2. Top floating bar: avatar + SafeShift + notifications.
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
                      GestureDetector(
                        onTap: () => context.push('/profile'),
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            gradient: AppColors.brandGradient,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: context.colors.outlineVariant,
                              width: 2,
                            ),
                            boxShadow: AppColors.cardShadow,
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'AZ',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GlassCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          radius: 999,
                          child: Row(
                            children: [
                              Icon(
                                Icons.bolt_rounded,
                                size: 18,
                                color: context.colors.primary,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'safeshift',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Narrow phones leave this pill ~130dp wide:
                              // let the city label shrink/ellipsize instead
                              // of overflowing the row.
                              Expanded(
                                child: Text(
                                  'Dar es Salaam',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  softWrap: false,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: context.colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _RoundIcon(
                        icon: Icons.local_offer_outlined,
                        onTap: () => context.push('/promotions'),
                      ),
                      const SizedBox(width: 10),
                      _RoundIcon(
                        icon: Icons.notifications_none_rounded,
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
                    onTap: _goToMyLocation,
                  ),
                  const SizedBox(height: 10),
                  _RoundIcon(
                    icon: Icons.swap_vert_rounded,
                    onTap: () => ref.read(rideProvider.notifier).swap(),
                  ),
                ],
              ),
            ),

            // 4. Draggable glass sheet — the whole funnel lives here.
            // No explicit controller: lets Flutter own the sheet lifecycle
            // and avoids "controller is already attached" crashes on rebuilds.
            DraggableScrollableSheet(
              initialChildSize: _initialSheetExtent,
              minChildSize: 0.32,
              maxChildSize: 0.92,
              snap: true,
              snapSizes: const [0.32, 0.52, 0.92],
              builder: (context, scrollController) => Container(
                decoration: BoxDecoration(
                  color: context.colors.surface.withValues(alpha: 0.94),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  border: Border.all(
                    color: context.colors.outlineVariant,
                    width: 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x334E5E73),
                      blurRadius: 40,
                      offset: Offset(0, -12),
                    ),
                  ],
                ),
                child: RideSheetBody(scrollController: scrollController),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surface.withValues(alpha: 0.92),
    shape: const CircleBorder(),
    elevation: 6,
    shadowColor: const Color(0x334E5E73),
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Icon(icon, size: 20, color: context.colors.onSurface),
      ),
    ),
  );
}
