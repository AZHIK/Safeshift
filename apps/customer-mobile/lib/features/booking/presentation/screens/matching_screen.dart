import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/driver_avatar_card.dart';
import '../../../../core/widgets/loading/loading_radar.dart';
import '../../providers/matching_provider.dart';

class MatchingScreen extends ConsumerStatefulWidget {
  const MatchingScreen({super.key});

  @override
  ConsumerState<MatchingScreen> createState() => _MatchingScreenState();
}

class _MatchingScreenState extends ConsumerState<MatchingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(matchingProvider.notifier).findDriver();
    });
  }

  Future<void> _cancel() async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Cancel this request?', 'Ghairi ombi hili?')),
        content: Text(
          tr(
            'Your driver search will be stopped.',
            'Utafutaji wa dereva utasimamishwa.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Keep searching', 'Endelea kutafuta')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Cancel request', 'Ghairi ombi')),
          ),
        ],
      ),
    );
    if (shouldCancel == true && mounted) {
      ref.read(matchingProvider.notifier).reset();
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final matching = ref.watch(matchingProvider);
    final driver = matching.driver;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const SizedBox.shrink(),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.lg),
                  child: driver == null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const LoadingRadar(),
                            const SizedBox(height: AppSizes.lg),
                            Text(
                              tr(
                                'Finding nearby drivers…',
                                'Inatafuta madereva wa karibu…',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyles.title.copyWith(fontSize: 18),
                            ),
                            const SizedBox(height: AppSizes.sm),
                            Text(
                              tr(
                                'Looking for verified vehicles within 5 km',
                                'Inatafuta magari yaliyothibitishwa ndani ya km 5',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyles.body.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: context.colors.secondary.withValues(
                                  alpha: 0.12,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.check_rounded,
                                color: context.colors.secondary,
                                size: 38,
                              ),
                            ),
                            const SizedBox(height: AppSizes.md),
                            Text(
                              tr('Driver found', 'Dereva amepatikana'),
                              style: TextStyles.headline.copyWith(fontSize: 21),
                            ),
                            const SizedBox(height: AppSizes.md),
                            DriverAvatarCard(driver: driver),
                            Text(
                              tr(
                                'Arriving in 7 min',
                                'Anafika baada ya dakika 7',
                              ),
                              style: TextStyles.title.copyWith(
                                color: context.colors.primary,
                              ),
                            ),
                            const SizedBox(height: AppSizes.xs),
                            Text(
                              tr(
                                'Your driver is on the way to your pickup location.',
                                'Dereva wako yuko njiani kuja mahali pa kuchukua.',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyles.body.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSizes.lg,
                AppSizes.md,
                AppSizes.lg,
                AppSizes.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PrimaryButton(
                    label: tr('Track Driver', 'Fuatilia Dereva'),
                    onPressed: driver == null
                        ? null
                        : () => context.push('/tracking'),
                  ),
                  TextButton(
                    onPressed: _cancel,
                    child: Text(tr('Cancel Request', 'Ghairi Ombi')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
