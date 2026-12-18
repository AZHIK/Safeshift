import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show SafeShiftRadii;

import '../../constants/app_colors.dart';
import '../../constants/app_sizes.dart';
import '../../theme/text_styles.dart';

/// The app's main call-to-action: a flat, solid, full-width button.
///
/// No gradients, glows or shine. [compact] gives a shorter (44) button for
/// dialogs; [width] constrains it when full width is wrong.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.compact = false,
    this.width,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final bool compact;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onPressed != null && !isLoading;
    final foreground = enabled ? colors.onPrimary : colors.onSurfaceVariant;
    const radius = BorderRadius.all(Radius.circular(SafeShiftRadii.md));
    return SizedBox(
      width: width ?? double.infinity,
      height: compact ? 44 : 52,
      child: Material(
        // Keep the brand colour while loading so the button doesn't flash grey.
        color: onPressed != null
            ? colors.primary
            : colors.surfaceContainerHighest,
        borderRadius: radius,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          borderRadius: radius,
          child: Center(
            child: isLoading
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colors.onPrimary,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyles.button.copyWith(color: foreground),
                        ),
                      ),
                      if (icon != null) ...[
                        const SizedBox(width: AppSizes.sm),
                        Icon(icon, size: 20, color: foreground),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
