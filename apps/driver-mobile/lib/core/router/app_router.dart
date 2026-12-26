import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/otp_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/documents/presentation/screens/documents_screen.dart';
import '../../features/earnings/presentation/screens/earnings_screen.dart';
import '../../features/home/domain/entities/driver_status.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/home/providers/home_provider.dart';
import '../../features/onboarding/presentation/screens/language_screen.dart';
import '../../features/onboarding/presentation/screens/onboarding_screen.dart';
import '../../features/phase9/presentation/phase9_screens.dart';
import '../../features/phase9/presentation/driver_verification_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/ratings/presentation/screens/ratings_screen.dart';
import '../../features/trips/presentation/screens/trip_detail_screen.dart';
import '../../features/trips/presentation/screens/trips_screen.dart';
import '../../features/vehicle/presentation/screens/vehicle_screen.dart';
import '../../features/wallet/wallet_screen.dart';
import '../constants/app_colors.dart';
import '../network/supabase_client.dart';
import 'route_guards.dart';

/// Provides the app router. There is NO /job-request, NO /active-trip and
/// NO /trip-summary route — every job-flow state lives inside /home.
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
    authProvider.select(
      (s) => (s.isAuthenticated, s.isInitialized, s.driverRegistered == true),
    ),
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
        isDriverRegistered: auth.driverRegistered == true,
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
      GoRoute(
        path: '/driver-onboarding',
        builder: (context, state) => const DriverOnboardingScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => MainScaffold(child: child),
        routes: <RouteBase>[
          GoRoute(
            path: '/home',
            builder: (context, state) => const HomeScreen(),
          ),
          GoRoute(
            path: '/trips',
            builder: (context, state) => const TripsScreen(),
          ),
          GoRoute(
            path: '/earnings',
            builder: (context, state) => const EarningsScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/trips/:id',
        builder: (context, state) =>
            TripDetailScreen(tripId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/wallet',
        builder: (context, state) => WalletScreen(
          openWithdraw: state.uri.queryParameters['action'] == 'withdraw',
        ),
      ),
      GoRoute(
        path: '/vehicle',
        builder: (context, state) => const VehicleScreen(),
      ),
      GoRoute(
        path: '/documents',
        builder: (context, state) => const DocumentsScreen(),
      ),
      GoRoute(
        path: '/ratings',
        builder: (context, state) => const RatingsScreen(),
      ),
      GoRoute(
        path: '/verification',
        builder: (context, state) => const DriverVerificationStatusScreen(),
      ),
      GoRoute(
        path: '/verification/edit',
        builder: (context, state) =>
            const DriverOnboardingScreen(editing: true),
      ),
      GoRoute(
        path: '/settings/notifications',
        builder: (context, state) => const NotificationPreferencesScreen(),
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
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Whether Supabase still holds a session (the driver has not signed out).
/// False when Supabase is not set up, e.g. in widget tests.
bool _hasSession(Ref ref) {
  try {
    return ref.read(supabaseProvider).auth.currentSession != null;
  } catch (_) {
    return false;
  }
}

/// Bottom-navigation shell with FOUR tabs. The bar is hidden while the
/// driver has an active job so the whole screen becomes the job experience.
class MainScaffold extends ConsumerWidget {
  const MainScaffold({super.key, required this.child});

  final Widget child;

  static const List<String> _tabs = <String>[
    '/home',
    '/trips',
    '/earnings',
    '/profile',
  ];

  int _indexFor(String location) {
    for (var i = 0; i < _tabs.length; i++) {
      if (location.startsWith(_tabs[i])) {
        return i;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final showNav = home.driverStatus.showBottomNav;
    final location = GoRouterState.of(context).uri.toString();
    final currentIndex = _indexFor(location);
    return Scaffold(
      body: child,
      extendBody: true,
      bottomNavigationBar: showNav
          ? Container(
              decoration: BoxDecoration(
                color: context.colors.surface,
                border: Border(
                  top: BorderSide(color: context.colors.outlineVariant),
                ),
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
                      label: tr('Trips', 'Safari'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      selectedIcon: const Icon(
                        Icons.account_balance_wallet_rounded,
                      ),
                      label: tr('Earnings', 'Mapato'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.person_outline_rounded),
                      selectedIcon: const Icon(Icons.person_rounded),
                      label: tr('Profile', 'Wasifu'),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}
