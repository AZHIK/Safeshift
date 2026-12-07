import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../constants/app_colors.dart';
import '../../constants/app_sizes.dart';
import '../../errors/error_handler.dart';
import '../../theme/text_styles.dart';

/// Shared error panel with a retry action for async list/detail screens.
class AppErrorView extends StatelessWidget {
  const AppErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final message = ErrorHandler.map(error).message;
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
            Text(message, textAlign: TextAlign.center, style: TextStyles.body),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: AppSizes.md),
              FilledButton(
                onPressed: onRetry,
                child: Text(tr('Try again', 'Jaribu tena')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
