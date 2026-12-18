// Boots the driver app: Hive cache, Supabase, then the router.
// Push notifications are initialized after first frame to reduce startup jank.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:safeshift_shared/safeshift_shared.dart'
    show safeShiftDefaultLocale;

import 'app.dart';
import 'core/l10n/app_locale.dart';
import 'core/cache/cache_service.dart';
import 'core/network/supabase_init.dart';
import 'core/notifications/push_service.dart';
import 'core/router/app_router.dart';
import 'shared/services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait<void>([
    CacheService.init(),
    SupabaseInit.ensureInitialized(),
  ]);
  final onboardingCompleted =
      await StorageService().readValue('onboarding_completed') == 'true';
  // A saved session means the driver never signed out: open on home, not on
  // the login screen, while the session and profile load in the background.
  final signedIn = await SupabaseInit.hasStoredSession();
  // Swahili unless English was chosen; null until a language is chosen.
  final language = await loadSavedLanguage();
  runApp(
    ProviderScope(
      overrides: [
        initialLanguageProvider.overrideWithValue(
          language ?? safeShiftDefaultLocale.languageCode,
        ),
        // The language is the first onboarding step.
        routerInitialLocationProvider.overrideWithValue(
          language == null
              ? '/language'
              : signedIn
              ? '/home'
              : onboardingCompleted
              ? '/login'
              : '/onboarding',
        ),
      ],
      child: const SafeShiftDriverApp(),
    ),
  );
  // Defer non-critical push setup so the first frame renders sooner.
  unawaited(PushService.initialize());
}
