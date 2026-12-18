import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/otp_screen.dart';
import '../../features/booking/presentation/screens/booking_screen.dart';
import '../../features/booking/presentation/screens/matching_screen.dart';
import '../../features/booking/presentation/screens/quote_screen.dart';
import '../../features/delivery/presentation/screens/delivery_confirmation_screen.dart';
import '../../features/history/presentation/screens/history_screen.dart';
import '../../features/history/presentation/screens/history_detail_screen.dart';
import '../../features/ride/presentation/screens/ride_screen.dart';
import '../../features/onboarding/presentation/screens/language_screen.dart';
import '../../features/onboarding/presentation/screens/onboarding_screen.dart';
import '../../features/phase9/presentation/phase9_screens.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/promotions/presentation/screens/promotions_screen.dart';
import '../../features/tracking/presentation/screens/tracking_screen.dart';
import '../constants/app_colors.dart';
import '../network/supabase_client.dart';
import 'route_guards.dart';

/// Provides the app router. Redirects run after session recovery so a valid
/// stored session opens the authenticated home instead of flashing login.
final routerInitialLocationProvider = Provider<String>((ref) => '/login');

///
/// One GoRouter lives for the whole app. Rebuilding it on auth changes would
/// restart navigation at [routerInitialLocationProvider] (e.g. /onboarding)
/// every time sign-in toggles a loading flag. Instead the redirect reads the
/// latest auth state and [refreshListenable] re-runs it when the fields that
/// matter for routing change.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(
    authProvider.select((s) => (s.isAuthenticated, s.isInitialized)),
    (_, _) => refresh.value++,
  );
  final router = GoRouter(
    initialLocation: ref.read(routerInitialLocationProvider),
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      return authRedirect(
        isAuthenticated: auth.isAuthenticated,
        isInitialized: auth.isInitialized,
        location: state.uri.path,
        hasSession: _hasSession(ref),
      );
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/language',
        builder: (context, state) => const LanguageScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(path: '/otp', builder: (context, state) => const OtpScreen()),
      ShellRoute(
        builder: (context, state, child) => MainScaffold(child: child),
        routes: <RouteBase>[
          GoRoute(
            path: '/home',
            builder: (context, state) => const RideScreen(),
          ),
          GoRoute(
            path: '/ride',
            builder: (context, state) => const RideScreen(),
          ),
          GoRoute(
            path: '/history',
            builder: (context, state) => const HistoryScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/booking',
        builder: (context, state) => const BookingScreen(),
      ),
      GoRoute(path: '/quote', builder: (context, state) => const QuoteScreen()),
      GoRoute(
        path: '/matching',
        builder: (context, state) => const MatchingScreen(),
      ),
      GoRoute(
        path: '/tracking',
        builder: (context, state) =>
            TrackingScreen(jobId: state.uri.queryParameters['jobId']),
      ),
      GoRoute(
        path: '/delivery',
        builder: (context, state) => const DeliveryConfirmationScreen(),
      ),
      GoRoute(
        path: '/history/:id',
        builder: (context, state) =>
            HistoryDetailScreen(jobId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/business',
        builder: (context, state) => const BusinessHubScreen(),
      ),
      GoRoute(
        path: '/business/register',
        builder: (context, state) => const BusinessRegisterScreen(),
      ),
      GoRoute(
        path: '/business/recurring',
        builder: (context, state) => const RecurringTemplatesScreen(),
      ),
      GoRoute(
        path: '/settings/notifications',
        builder: (context, state) => const NotificationPreferencesScreen(),
      ),
      GoRoute(
        path: '/promotions',
        builder: (context, state) => const PromotionsScreen(),
      ),
      GoRoute(
        path: '/settings/account',
        builder: (context, state) => const AccountSettingsScreen(),
      ),
      GoRoute(
        path: '/settings/privacy',
        builder: (context, state) => const PrivacyDataScreen(),
      ),
      GoRoute(
        path: '/disputes',
        builder: (context, state) => const DisputesListScreen(),
      ),
      GoRoute(
        path: '/disputes/new',
        builder: (context, state) => const DisputeCreateScreen(),
      ),
      GoRoute(
        path: '/disputes/:id',
        builder: (context, state) =>
            DisputeDetailScreen(disputeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/support',
        builder: (context, state) => const SupportHomeScreen(),
      ),
      GoRoute(
        path: '/support/new',
        builder: (context, state) => const SupportCreateScreen(),
      ),
      GoRoute(
        path: '/support/:id',
        builder: (context, state) =>
            SupportDetailScreen(ticketId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/safety/contacts',
        builder: (context, state) => const EmergencyContactsScreen(),
      ),
      GoRoute(
        path: '/reviews',
        builder: (context, state) => const MyReviewsScreen(),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Whether Supabase still holds a session (the user has not signed out).
/// False when Supabase is not set up, e.g. in widget tests.
bool _hasSession(Ref ref) {
  try {
    return ref.read(supabaseProvider).auth.currentSession != null;
  } catch (_) {
    return false;
  }
}

/// Bottom-navigation shell for the main tabs.
class MainScaffold extends StatelessWidget {
  const MainScaffold({super.key, required this.child});

  final Widget child;

  static const List<String> _tabs = <String>['/home', '/history', '/profile'];

  int _indexFor(String location) {
    if (location.startsWith('/ride')) return 0;
    for (var i = 0; i < _tabs.length; i++) {
      if (location.startsWith(_tabs[i])) {
        return i;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    final currentIndex = _indexFor(location);
    return Scaffold(
      body: child,
      // The map extends to the bottom edge. RideSheetBody reserves space
      // so the confirm action can scroll above the navigation bar.
      extendBody: true,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(top: BorderSide(color: context.colors.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: (index) => context.go(_tabs[index]),
            backgroundColor: Colors.transparent,
            elevation: 0,
            height: 64,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: <NavigationDestination>[
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: tr('Home', 'Mwanzo'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.history_rounded),
                label: tr('History', 'Historia'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.person_outline_rounded),
                selectedIcon: const Icon(Icons.person_rounded),
                label: tr('Profile', 'Wasifu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
