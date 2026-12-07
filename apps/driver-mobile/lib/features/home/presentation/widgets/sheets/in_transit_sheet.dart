import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../../../core/widgets/buttons/primary_button.dart';
import '../../../../../core/widgets/cards/info_card.dart';
import '../../../../phase9/presentation/phase9_screens.dart';
import '../../../data/driver_route_service.dart';
import '../../../providers/home_provider.dart';
import '../../../providers/job_recipient_provider.dart';
import '../../../providers/job_stops_provider.dart';
import '../../../../../core/network/supabase_client.dart';
import 'sheet_handle.dart';

/// In-transit sheet: destination + remaining distance + ETA.
class InTransitSheet extends ConsumerWidget {
  const InTransitSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final job = home.activeJob;
    if (job == null) return const SizedBox.shrink();
    final recipient = home.isMockMode
        ? null
        : ref.watch(jobRecipientProvider(job.id)).value;
    final stops = home.isMockMode
        ? const <JobStop>[]
        : (ref.watch(jobStopsProvider(job.id)).value ?? const <JobStop>[]);
    final nextStop = stops.where((s) => !s.completed).firstOrNull;
    final route = ref.watch(liveRouteProvider);
    final routeLabel = switch (route) {
      null => tr('Waiting for GPS…', 'Inasubiri GPS…'),
      LiveRouteView(hasError: true) => tr(
        'Route to destination unavailable',
        'Njia ya kwenda unakoenda haipatikani',
      ),
      LiveRouteView(isLoading: true) => tr(
        'Calculating route to destination…',
        'Inakokotoa njia ya kwenda unakoenda…',
      ),
      _ => tr(
        '${route.distanceKm.toStringAsFixed(1)} km remaining · ETA ${route.durationMin} min',
        'km ${route.distanceKm.toStringAsFixed(1)} zimebaki · unafika baada ya dakika ${route.durationMin}',
      ),
    };
    return ListView(
      shrinkWrap: true,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSizes.lg,
        AppSizes.sm,
        AppSizes.lg,
        AppSizes.lg,
      ),
      children: [
        const SheetHandle(),
        Text(
          tr('On the way', 'Njiani'),
          style: TextStyles.headline.copyWith(fontSize: 18),
        ),
        const SizedBox(height: AppSizes.sm),
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              const SizedBox(height: AppSizes.sm),
              Text(
                routeLabel,
                style: TextStyles.body.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              if (recipient != null) ...[
                const SizedBox(height: AppSizes.sm),
                Row(
                  children: [
                    Icon(
                      Icons.person_pin_circle_outlined,
                      size: 18,
                      color: context.colors.primary,
                    ),
                    const SizedBox(width: AppSizes.sm),
                    Expanded(
                      child: Text(
                        tr(
                          'Deliver to ${recipient.name} · ${recipient.phone}',
                          'Fikisha kwa ${recipient.name} · ${recipient.phone}',
                        ),
                        style: TextStyles.body,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (stops.isNotEmpty) ...[
          const SizedBox(height: AppSizes.md),
          _StopsCard(jobId: job.id, stops: stops, nextStopId: nextStop?.id),
        ],
        const SizedBox(height: AppSizes.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TextButton.icon(
              onPressed: () => shareTrip(context, ref, job.id),
              icon: const Icon(Icons.share_outlined),
              label: Text(tr('Share trip', 'Shiriki safari')),
            ),
            TextButton.icon(
              onPressed: () => raiseSos(context, ref, job.id),
              icon: Icon(Icons.emergency_outlined, color: context.colors.error),
              label: Text('SOS', style: TextStyle(color: context.colors.error)),
            ),
          ],
        ),
        PrimaryButton(
          label: nextStop == null
              ? tr('Arrived at destination', 'Umefika unakoenda')
              : tr(
                  'Finish stop ${nextStop.sequence - 1} first',
                  'Maliza kituo ${nextStop.sequence - 1} kwanza',
                ),
          icon: Icons.flag_rounded,
          onPressed: nextStop == null
              ? () => ref.read(homeProvider.notifier).advanceStage()
              : null,
        ),
        TextButton(
          onPressed: () => context.push('/support'),
          child: Text(tr('Problem / Support', 'Tatizo / Msaada')),
        ),
      ],
    );
  }
}

/// Extra stops on the way, completed in order before the destination.
class _StopsCard extends ConsumerStatefulWidget {
  const _StopsCard({
    required this.jobId,
    required this.stops,
    required this.nextStopId,
  });

  final String jobId;
  final List<JobStop> stops;
  final String? nextStopId;

  @override
  ConsumerState<_StopsCard> createState() => _StopsCardState();
}

class _StopsCardState extends ConsumerState<_StopsCard> {
  bool _busy = false;

  Future<void> _complete(String stopId) async {
    setState(() => _busy = true);
    try {
      await completeJobStop(ref.read(supabaseProvider), stopId);
      ref.invalidate(jobStopsProvider(widget.jobId));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Could not complete the stop. Try again.',
                'Imeshindikana kukamilisha kituo. Jaribu tena.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Stops on the way', 'Vituo njiani'), style: TextStyles.title),
          const SizedBox(height: AppSizes.sm),
          for (final stop in widget.stops)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSizes.sm),
              child: Row(
                children: [
                  Icon(
                    stop.completed
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: stop.completed
                        ? context.colors.primary
                        : context.colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSizes.sm),
                  Expanded(
                    child: Text(
                      stop.address,
                      style: TextStyles.body.copyWith(
                        decoration: stop.completed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (stop.id == widget.nextStopId)
                    TextButton(
                      onPressed: _busy ? null : () => _complete(stop.id),
                      child: Text(tr('Done', 'Imekamilika')),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
