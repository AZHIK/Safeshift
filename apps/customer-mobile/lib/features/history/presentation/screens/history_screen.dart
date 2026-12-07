import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../providers/history_provider.dart';
import '../widgets/history_job_tile.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});
  static const List<String> _filters = <String>[
    'All',
    'Completed',
    'Cancelled',
    'In Progress',
  ];

  /// The filter key in the app language.
  static String _filterLabel(String filter) => switch (filter) {
    'Completed' => tr('Completed', 'Imekamilika'),
    'Cancelled' => tr('Cancelled', 'Imeghairiwa'),
    'In Progress' => tr('In Progress', 'Inaendelea'),
    _ => tr('All', 'Zote'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(historyFilterProvider);
    final jobsAsync = ref.watch(filteredHistoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('My Trips', 'Safari Zangu'))),
      body: Column(
        children: <Widget>[
          SizedBox(
            height: 58,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.lg,
                vertical: AppSizes.sm,
              ),
              scrollDirection: Axis.horizontal,
              itemCount: _filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppSizes.sm),
              itemBuilder: (context, index) {
                final filter = _filters[index];
                final isSelected = selected == filter;
                return ChoiceChip(
                  label: Text(_filterLabel(filter)),
                  selected: isSelected,
                  showCheckmark: false,
                  selectedColor: context.colors.primary,
                  labelStyle: TextStyle(
                    color: isSelected
                        ? context.colors.onPrimary
                        : context.colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) =>
                      ref.read(historyFilterProvider.notifier).select(filter),
                );
              },
            ),
          ),
          Expanded(
            child: jobsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) {
                final failure = ErrorHandler.map(error, stackTrace: stack);
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSizes.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 56,
                          color: context.colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: AppSizes.md),
                        Text(
                          failure.message,
                          textAlign: TextAlign.center,
                          style: TextStyles.body,
                        ),
                        const SizedBox(height: AppSizes.md),
                        PrimaryButton(
                          label: tr('Try again', 'Jaribu tena'),
                          onPressed: () =>
                              ref.read(historyProvider.notifier).refresh(),
                        ),
                      ],
                    ),
                  ),
                );
              },
              data: (jobs) => jobs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSizes.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.route_outlined,
                              size: 56,
                              color: context.colors.primary,
                            ),
                            const SizedBox(height: AppSizes.md),
                            Text(
                              tr('No trips yet', 'Bado hakuna safari'),
                              style: TextStyles.title.copyWith(fontSize: 18),
                            ),
                            const SizedBox(height: AppSizes.md),
                            PrimaryButton(
                              label: tr(
                                'Book your first move',
                                'Agiza safari yako ya kwanza',
                              ),
                              onPressed: () => context.go('/home'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () =>
                          ref.read(historyProvider.notifier).refresh(),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSizes.lg,
                          AppSizes.xs,
                          AppSizes.lg,
                          AppSizes.lg,
                        ),
                        itemCount: jobs.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSizes.sm),
                        itemBuilder: (context, index) => HistoryJobTile(
                          job: jobs[index],
                          onTap: () =>
                              context.push('/history/${jobs[index].id}'),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
