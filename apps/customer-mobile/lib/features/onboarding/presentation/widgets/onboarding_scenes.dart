import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr, SafeShiftRadii;

import '../../../../core/constants/app_colors.dart';
import '../../domain/entities/onboarding_slide.dart';

const _radius = BorderRadius.all(Radius.circular(SafeShiftRadii.base));

/// The visual half of an onboarding slide: a small, real-looking preview of
/// the app built from widgets (no illustrations), on a tinted panel.
class OnboardingSceneView extends StatelessWidget {
  const OnboardingSceneView({super.key, required this.scene});

  final OnboardingScene scene;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: _radius,
      child: ColoredBox(
        color: context.colors.primaryContainer,
        child: switch (scene) {
          OnboardingScene.route => const _RouteScene(),
          OnboardingScene.price => const _PriceScene(),
          OnboardingScene.track => const _TrackScene(),
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Scenes
// ---------------------------------------------------------------------------

class _RouteScene extends StatelessWidget {
  const _RouteScene();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const _MapBackdrop(progress: null),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: _Rise(
            delay: 120,
            child: _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Stop(
                    icon: Icons.trip_origin_rounded,
                    label: 'Kariakoo Market',
                    primary: true,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 9),
                    child: Container(
                      width: 1.5,
                      height: 12,
                      color: context.colors.outlineVariant,
                    ),
                  ),
                  const _Stop(
                    icon: Icons.location_on_rounded,
                    label: 'Mikocheni B',
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _VehicleChip(
                          icon: Icons.two_wheeler_rounded,
                          label: tr('Bike', 'Pikipiki'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: _VehicleChip(
                          icon: Icons.local_shipping_outlined,
                          label: 'Kirikuu',
                          selected: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: _VehicleChip(
                          icon: Icons.fire_truck_outlined,
                          label: 'Canter',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PriceScene extends StatelessWidget {
  const _PriceScene();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        const Opacity(opacity: 0.5, child: _MapBackdrop(progress: null)),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // A second option peeking out behind, for depth.
                Positioned(
                  left: 14,
                  right: 14,
                  top: -14,
                  child: _Rise(
                    delay: 60,
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.7),
                        borderRadius: _radius,
                      ),
                    ),
                  ),
                ),
                _Rise(
                  delay: 140,
                  child: _Card(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              tr('Your price', 'Bei yako'),
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            _Tag(label: tr('Fixed', 'Haibadiliki')),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'TZS 45,000',
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Divider(height: 1, color: colors.outlineVariant),
                        const SizedBox(height: 12),
                        _PriceRow(
                          icon: Icons.local_shipping_outlined,
                          label: 'Kirikuu',
                          value: tr('Up to 1 tonne', 'Hadi tani 1'),
                        ),
                        _PriceRow(
                          icon: Icons.route_outlined,
                          label: tr('Distance', 'Umbali'),
                          value: '12.4 km',
                        ),
                        _PriceRow(
                          icon: Icons.schedule_rounded,
                          label: tr('Time', 'Muda'),
                          value: tr('35 min', 'dk 35'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TrackScene extends StatelessWidget {
  const _TrackScene();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        const _MapBackdrop(progress: 0.55),
        Positioned(
          top: 16,
          left: 16,
          child: _Rise(
            delay: 80,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.onSurface,
                borderRadius: _radius,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.near_me_rounded, size: 16, color: colors.surface),
                  const SizedBox(width: 6),
                  Text(
                    tr('Arriving in 8 min', 'Anafika baada ya dk 8'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.surface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: _Rise(
            delay: 160,
            child: _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: _radius,
                        ),
                        child: Text(
                          'JM',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Juma M.',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                            Text(
                              'Kirikuu · T 482 DKL',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.verified_rounded,
                        size: 20,
                        color: colors.primary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      const _Tag(label: 'M-Pesa', neutral: true),
                      const _Tag(label: 'Mixx by Yas', neutral: true),
                      const _Tag(label: 'Airtel Money', neutral: true),
                      _Tag(label: tr('Cash', 'Taslimu'), neutral: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Map backdrop: quiet streets and the route, drawn in code
// ---------------------------------------------------------------------------

class _MapBackdrop extends StatelessWidget {
  const _MapBackdrop({required this.progress});

  /// Where the vehicle is along the route (0–1); null draws no vehicle.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => CustomPaint(
        painter: _MapPainter(
          street: colors.surface.withValues(alpha: 0.75),
          block: colors.surface.withValues(alpha: 0.35),
          route: colors.primary,
          ink: colors.onSurface,
          drawn: t,
          vehicle: progress == null ? null : progress! * t,
        ),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.street,
    required this.block,
    required this.route,
    required this.ink,
    required this.drawn,
    required this.vehicle,
  });

  final Color street;
  final Color block;
  final Color route;
  final Color ink;
  final double drawn;
  final double? vehicle;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // City blocks.
    final blockPaint = Paint()..color = block;
    const cells = [
      (0.06, 0.08, 0.22, 0.16),
      (0.34, 0.05, 0.18, 0.2),
      (0.62, 0.1, 0.3, 0.14),
      (0.08, 0.34, 0.16, 0.2),
      (0.7, 0.32, 0.2, 0.22),
      (0.38, 0.4, 0.2, 0.12),
    ];
    for (final (x, y, cw, ch) in cells) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x * w, y * h, cw * w, ch * h),
          const Radius.circular(4),
        ),
        blockPaint,
      );
    }

    // Streets.
    final streetPaint = Paint()
      ..color = street
      ..strokeWidth = 10
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(0, h * 0.28), Offset(w, h * 0.24), streetPaint)
      ..drawLine(Offset(0, h * 0.62), Offset(w, h * 0.58), streetPaint)
      ..drawLine(Offset(w * 0.3, 0), Offset(w * 0.26, h), streetPaint)
      ..drawLine(Offset(w * 0.64, 0), Offset(w * 0.68, h), streetPaint)
      ..drawLine(
        Offset(-w * 0.1, h * 0.95),
        Offset(w * 1.1, h * 0.05),
        streetPaint..strokeWidth = 6,
      );

    // Route from the pickup (lower left) to the drop-off (upper right).
    final start = Offset(w * 0.16, h * 0.5);
    final end = Offset(w * 0.8, h * 0.16);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(w * 0.27, h * 0.48)
      ..lineTo(w * 0.28, h * 0.26)
      ..lineTo(w * 0.66, h * 0.245)
      ..lineTo(w * 0.67, h * 0.16)
      ..lineTo(end.dx, end.dy);
    final metric = path.computeMetrics().first;
    final routePaint = Paint()
      ..color = route
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(metric.extractPath(0, metric.length * drawn), routePaint);

    // Pickup dot.
    canvas
      ..drawCircle(start, 8, Paint()..color = route.withValues(alpha: 0.2))
      ..drawCircle(start, 5, Paint()..color = route)
      ..drawCircle(start, 2, Paint()..color = street.withValues(alpha: 1));

    // Drop-off pin, once the line reaches it.
    if (drawn > 0.95) {
      final pin = Paint()..color = ink;
      canvas
        ..drawCircle(end.translate(0, -8), 7, pin)
        ..drawPath(
          Path()
            ..moveTo(end.dx - 5, end.dy - 5)
            ..lineTo(end.dx + 5, end.dy - 5)
            ..lineTo(end.dx, end.dy + 2)
            ..close(),
          pin,
        )
        ..drawCircle(
          end.translate(0, -8),
          2.5,
          Paint()..color = street.withValues(alpha: 1),
        );
    }

    final at = vehicle;
    if (at != null) _drawVehicle(canvas, metric, at);
  }

  void _drawVehicle(Canvas canvas, PathMetric metric, double at) {
    final tangent = metric.getTangentForOffset(metric.length * at);
    if (tangent == null) return;
    final p = tangent.position;
    canvas
      ..drawCircle(p, 14, Paint()..color = route.withValues(alpha: 0.18))
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: p, width: 20, height: 20),
          const Radius.circular(6),
        ),
        Paint()..color = route,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: p, width: 8, height: 8),
          const Radius.circular(2),
        ),
        Paint()..color = street.withValues(alpha: 1),
      );
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.drawn != drawn ||
      old.vehicle != vehicle ||
      old.route != route ||
      old.street != street;
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

/// Fades and lifts its child in once, after [delay] ms.
class _Rise extends StatefulWidget {
  const _Rise({required this.child, this.delay = 0});
  final Widget child;
  final int delay;

  @override
  State<_Rise> createState() => _RiseState();
}

class _RiseState extends State<_Rise> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    offset: _shown ? Offset.zero : const Offset(0, 0.12),
    duration: const Duration(milliseconds: 450),
    curve: Curves.easeOutCubic,
    child: AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: const Duration(milliseconds: 350),
      child: widget.child,
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: _radius,
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A111827),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: child,
  );
}

class _Stop extends StatelessWidget {
  const _Stop({required this.icon, required this.label, this.primary = false});
  final IconData icon;
  final String label;
  final bool primary;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        icon,
        size: 20,
        color: primary ? context.colors.primary : context.colors.onSurface,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: context.colors.onSurface,
          ),
        ),
      ),
    ],
  );
}

class _VehicleChip extends StatelessWidget {
  const _VehicleChip({
    required this.icon,
    required this.label,
    this.selected = false,
  });
  final IconData icon;
  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: selected ? colors.primaryContainer : colors.surface,
        borderRadius: _radius,
        border: Border.all(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 22,
            color: selected ? colors.primary : colors.onSurfaceVariant,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? colors.primary : colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.neutral = false});
  final String label;
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: neutral
            ? colors.surfaceContainerHighest
            : AppColors.success.withValues(alpha: 0.12),
        borderRadius: _radius,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: neutral ? colors.onSurface : AppColors.success,
        ),
      ),
    );
  }
}
