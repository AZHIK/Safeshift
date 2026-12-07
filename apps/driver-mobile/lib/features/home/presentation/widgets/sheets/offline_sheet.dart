import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../../auth/providers/auth_provider.dart';
import '../../../providers/home_provider.dart';
import '../online_toggle.dart';
import 'sheet_handle.dart';

String _tzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

/// Offline sheet: toggle + today's stats row.
class OfflineSheet extends ConsumerWidget {
  const OfflineSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final auth = ref.watch(authProvider);
    final verified = auth.canGoOnline;
    final status = auth.driverVerificationStatus ?? 'pending';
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
        if (!verified) ...[
          Card(
            color: context.colors.tertiary.withValues(alpha: 0.1),
            child: ListTile(
              leading: Icon(
                Icons.verified_user_outlined,
                color: context.colors.tertiary,
              ),
              title: Text(
                status == 'rejected'
                    ? tr(
                        'Verification needs attention',
                        'Uthibitisho unahitaji kurekebishwa',
                      )
                    : tr('Verification in review', 'Uthibitisho unakaguliwa'),
                style: TextStyles.title.copyWith(fontSize: 14),
              ),
              subtitle: Text(
                status == 'rejected'
                    ? tr(
                        'Re-upload the requested documents to apply again.',
                        'Pakia upya nyaraka zilizoombwa ili kuomba tena.',
                      )
                    : tr(
                        'You can go online after SafeShift approves your documents.',
                        'Utaweza kuingia mtandaoni SafeShift ikishaidhinisha nyaraka zako.',
                      ),
                style: TextStyles.caption,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(
                status == 'rejected' ? '/documents' : '/verification',
              ),
            ),
          ),
          const SizedBox(height: AppSizes.sm),
        ],
        OnlineToggle(isOnline: false, onTap: () => _goOnline(context, ref)),
        if (!verified) ...[
          const SizedBox(height: AppSizes.xs),
          Text(
            tr(
              'Going online is locked until verification is complete.',
              'Kuingia mtandaoni kumefungwa hadi uthibitisho ukamilike.',
            ),
            textAlign: TextAlign.center,
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSizes.md),
        Row(
          children: [
            SheetStat(
              value: '${home.completedToday}',
              label: tr('Today\'s trips', 'Safari za leo'),
            ),
            SheetStat(
              value: _tzs(home.todayEarnings),
              label: tr('Earnings', 'Mapato'),
            ),
            SheetStat(
              value: '${(home.acceptanceRate * 100).round()}%',
              label: tr('Acceptance', 'Ukubali'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _goOnline(BuildContext context, WidgetRef ref) async {
    if (!ref.read(authProvider).canGoOnline) {
      final status =
          ref.read(authProvider).driverVerificationStatus ?? 'pending';
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Verification required', 'Uthibitisho unahitajika')),
          content: Text(
            status == 'rejected'
                ? tr(
                    'Your verification was rejected. Re-upload the requested documents before going online.',
                    'Uthibitisho wako umekataliwa. Pakia upya nyaraka zilizoombwa kabla ya kuingia mtandaoni.',
                  )
                : tr(
                    'SafeShift is still reviewing your documents. You can go online once approved.',
                    'SafeShift bado inakagua nyaraka zako. Utaweza kuingia mtandaoni zikiidhinishwa.',
                  ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final asked = ref.read(homePermissionsProvider);
    if (!asked) {
      final location = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            tr('Allow location access?', 'Ruhusu ufikiaji wa mahali?'),
          ),
          content: Text(
            tr(
              'SafeShift Driver needs your location to match you with nearby jobs.',
              'SafeShift Driver inahitaji mahali ulipo ili ikupe kazi zilizo karibu.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Not now', 'Si sasa')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Allow', 'Ruhusu')),
            ),
          ],
        ),
      );
      if (location != true) return;
      if (!context.mounted) return;
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Allow notifications?', 'Ruhusu arifa?')),
          content: Text(
            tr(
              'Get notified instantly about new job requests.',
              'Pata arifa papo hapo kuhusu maombi mapya ya kazi.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Not now', 'Si sasa')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Allow', 'Ruhusu')),
            ),
          ],
        ),
      );
      ref.read(homePermissionsProvider.notifier).markAsked();
    }
    ref.read(homeProvider.notifier).goOnline();
  }
}
