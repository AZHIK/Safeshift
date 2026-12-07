import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../providers/ratings_provider.dart';

/// Pushed route: recent customer ratings.
class RatingsScreen extends ConsumerWidget {
  const RatingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratingsAsync = ref.watch(ratingsStateProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ratings', 'Tathmini'))),
      body: ratingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) {
          final failure = ErrorHandler.map(error, stackTrace: stack);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSizes.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(failure.message, textAlign: TextAlign.center),
                  const SizedBox(height: AppSizes.md),
                  PrimaryButton(
                    label: tr('Try again', 'Jaribu tena'),
                    onPressed: () =>
                        ref.read(ratingsStateProvider.notifier).refresh(),
                  ),
                ],
              ),
            ),
          );
        },
        data: (ratings) {
          final average = averageRating(ratings);
          return RefreshIndicator(
            onRefresh: () => ref.read(ratingsStateProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.all(AppSizes.lg),
              children: [
                InfoCard(
                  child: Row(
                    children: [
                      Text(
                        average.toStringAsFixed(1),
                        style: TextStyles.display.copyWith(fontSize: 40),
                      ),
                      const SizedBox(width: AppSizes.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: List.generate(
                                5,
                                (i) => Icon(
                                  Icons.star_rounded,
                                  size: 20,
                                  color: average.round() > i
                                      ? context.colors.tertiary
                                      : context.colors.outlineVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr(
                                '${ratings.length} recent ratings',
                                'Tathmini ${ratings.length} za karibuni',
                              ),
                              style: TextStyles.caption.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.md),
                for (final rating in ratings) ...[
                  InfoCard(
                    padding: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rating.raterName,
                                style: TextStyles.title,
                              ),
                            ),
                            Row(
                              children: List.generate(
                                5,
                                (i) => Icon(
                                  Icons.star_rounded,
                                  size: 14,
                                  color: rating.score > i
                                      ? context.colors.tertiary
                                      : context.colors.outlineVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          rating.comment ?? tr('No comment', 'Hakuna maoni'),
                          style: TextStyles.body,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          rating.createdAt == null
                              ? ''
                              : DateFormat('d MMM yyyy')
                                    .format(rating.createdAt!),
                          style: TextStyles.caption.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSizes.sm),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
