import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'text_styles.dart';
import 'tokens.dart';

/// Material themes shared by both SafeShift mobile apps.
abstract final class AppTheme {
  static final lightTheme = _build(Brightness.light);
  static final darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: SafeShiftColors.primary,
      brightness: brightness,
      primary: dark ? const Color(0xFF8FB4FF) : SafeShiftColors.primary,
      onPrimary: dark ? const Color(0xFF00205F) : Colors.white,
      primaryContainer: dark
          ? const Color(0xFF1B2D52)
          : SafeShiftColors.primaryLight,
      onPrimaryContainer: dark
          ? const Color(0xFFD9E4FF)
          : const Color(0xFF00349E),
      secondary: dark ? const Color(0xFF83DCB7) : const Color(0xFF176449),
      onSecondary: dark ? const Color(0xFF073B2A) : Colors.white,
      secondaryContainer: dark
          ? const Color(0xFF1A3B31)
          : const Color(0xFFE4F4EB),
      onSecondaryContainer: dark
          ? const Color(0xFFABE9CA)
          : const Color(0xFF15563D),
      tertiary: dark ? const Color(0xFFF2C36B) : const Color(0xFF805300),
      onTertiary: dark ? const Color(0xFF402C05) : Colors.white,
      error: dark ? const Color(0xFFFFB4AB) : const Color(0xFFAD2929),
      surface: dark ? const Color(0xFF181B20) : SafeShiftColors.surface,
      surfaceContainerLow: dark
          ? const Color(0xFF1D2026)
          : const Color(0xFFF6F7F9),
      surfaceContainer: dark
          ? const Color(0xFF22262D)
          : const Color(0xFFF1F3F5),
      surfaceContainerHigh: dark
          ? const Color(0xFF292E36)
          : const Color(0xFFEBEEF1),
      surfaceContainerHighest: dark
          ? const Color(0xFF323842)
          : const Color(0xFFE4E7EB),
      onSurface: dark ? const Color(0xFFF3F4F6) : SafeShiftColors.textPrimary,
      onSurfaceVariant: dark
          ? const Color(0xFFA9B0BB)
          : SafeShiftColors.textSecondary,
      outline: dark ? const Color(0xFF59606B) : const Color(0xFFD1D5DB),
      outlineVariant: dark ? const Color(0xFF353B44) : SafeShiftColors.divider,
    );
    final overlay =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: scheme.surface,
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
            );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF111316)
          : SafeShiftColors.background,
      dividerColor: scheme.outlineVariant,
      fontFamily: TextStyles.fontFamily,
      appBarTheme: AppBarTheme(
        systemOverlayStyle: overlay,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      // Flat, solid buttons: no gradients, glows or shadows.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.surfaceContainerHighest,
          disabledForegroundColor: scheme.onSurfaceVariant,
          elevation: 0,
          textStyle: TextStyles.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, 52),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          shadowColor: Colors.transparent,
          textStyle: TextStyles.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
          textStyle: TextStyles.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: TextStyles.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          ),
        ),
      ),
      // Floating map buttons: same 8 radius as everything else.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 2,
        focusElevation: 2,
        hoverElevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.base),
        ),
      ),
      // Flat cards: hairline border, no shadow.
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.lg),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.lg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
        ),
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            size: 24,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyles.caption.copyWith(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.sm),
        ),
        selectedColor: scheme.primaryContainer,
        backgroundColor: scheme.surface,
        side: BorderSide(color: scheme.outlineVariant),
        // The colour must be explicit: a theme labelStyle replaces Flutter's
        // default chip text colour, and without one labels rendered white on
        // the white light-mode chip.
        labelStyle: TextStyles.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        secondaryLabelStyle: TextStyles.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SafeShiftRadii.lg),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: TextStyles.body.copyWith(color: scheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SafeShiftRadii.md),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyles.display,
        headlineMedium: TextStyles.headline,
        headlineLarge: TextStyles.display,
        titleMedium: TextStyles.title,
        titleLarge: TextStyles.title,
        bodyLarge: TextStyles.body,
        bodyMedium: TextStyles.body,
        bodySmall: TextStyles.caption,
        labelLarge: TextStyles.button,
        labelSmall: TextStyles.overline,
      ),
    );
  }
}
