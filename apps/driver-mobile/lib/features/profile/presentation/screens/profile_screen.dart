import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../features/auth/providers/auth_provider.dart';
import '../../providers/profile_provider.dart';

/// Pushed route: driver profile with links to vehicle/documents/ratings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final driverAsync = ref.watch(driverProfileStateProvider);
    final driver = driverAsync.value;

    if (driverAsync.isLoading && driver == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (driverAsync.hasError && driver == null) {
      final failure = ErrorHandler.map(
        driverAsync.error!,
        stackTrace: driverAsync.stackTrace,
      );
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: Padding(
          padding: const EdgeInsets.all(AppSizes.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              FilledButton(
                onPressed: () => ref
                    .read(driverProfileStateProvider.notifier)
                    .refreshProfile(),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    if (driver == null) {
      // The router normally keeps unregistered drivers on /driver-onboarding,
      // but handle a missing profile gracefully instead of crashing on null.
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: Padding(
          padding: const EdgeInsets.all(AppSizes.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 64,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(height: AppSizes.md),
              const Text(
                'No profile yet',
                textAlign: TextAlign.center,
                style: TextStyles.headline,
              ),
              const SizedBox(height: AppSizes.xs),
              Text(
                'Complete your profile to start driving.',
                textAlign: TextAlign.center,
                style: TextStyles.body.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSizes.md),
              FilledButton.icon(
                onPressed: () => context.go('/driver-onboarding'),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Continue onboarding'),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(AppSizes.lg),
        children: [
          InfoCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: context.colors.primary.withValues(
                    alpha: 0.12,
                  ),
                  child: Text(
                    driver.initials,
                    style: TextStyles.headline.copyWith(
                      color: context.colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSizes.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              driver.fullName,
                              style: TextStyles.title.copyWith(fontSize: 16),
                            ),
                          ),
                          if (driver.verified)
                            Tooltip(
                              message: 'Verified driver',
                              child: Icon(
                                Icons.verified_rounded,
                                size: 18,
                                color: context.colors.primary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: context.colors.tertiary,
                          ),
                          Text(
                            ' ${driver.rating.toStringAsFixed(1)} · ${driver.completedTrips} trips',
                            style: TextStyles.caption.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        driver.zone,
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
          const _SectionTitle('Driver'),
          _Tile(
            icon: Icons.phone_outlined,
            label: driver.phone,
            onTap: () => AppSnackbar.showInfo(
              context,
              'Phone actions are not available yet',
            ),
          ),
          _Tile(
            icon: Icons.local_shipping_outlined,
            label: 'Vehicle',
            onTap: () => context.push('/vehicle'),
          ),
          _Tile(
            icon: Icons.badge_outlined,
            label: 'Documents',
            onTap: () => context.push('/documents'),
          ),
          _Tile(
            icon: Icons.star_outline_rounded,
            label: 'Ratings',
            onTap: () => context.push('/ratings'),
          ),
          _Tile(
            icon: Icons.verified_user_outlined,
            label: 'Verification status',
            onTap: () => context.push('/verification'),
          ),
          const SizedBox(height: AppSizes.sm),
          const _SectionTitle('Account'),
          _Tile(
            icon: Icons.manage_accounts_outlined,
            label: 'Account Settings',
            onTap: () => context.push('/settings/account'),
          ),
          _Tile(
            icon: Icons.notifications_none_rounded,
            label: 'Notifications',
            onTap: () => context.push('/settings/notifications'),
          ),
          const SizedBox(height: AppSizes.sm),
          const _SectionTitle('Safety'),
          _Tile(
            icon: Icons.contact_emergency_outlined,
            label: 'Emergency Contacts',
            onTap: () => context.push('/safety/contacts'),
          ),
          const SizedBox(height: AppSizes.sm),
          const _SectionTitle('Support'),
          _Tile(
            icon: Icons.gavel_outlined,
            label: 'Disputes',
            onTap: () => context.push('/disputes'),
          ),
          _Tile(
            icon: Icons.headset_mic_outlined,
            label: 'Contact Support',
            onTap: () => context.push('/support'),
          ),
          _Tile(
            icon: Icons.description_outlined,
            label: 'Terms & Privacy',
            onTap: () => context.push('/settings/privacy'),
          ),
          const SizedBox(height: AppSizes.sm),
          const _SectionTitle('About'),
          const _TileStatic(label: 'App version', value: 'v0.1.0'),
          const SizedBox(height: AppSizes.lg),
          OutlinedButton.icon(
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Log out?'),
                  content: const Text(
                    'You will need to sign in again to drive.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Log out'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                ref.read(authProvider.notifier).signOut();
                ref.read(driverProfileStateProvider.notifier).clearProfile();
                if (context.mounted) context.go('/login');
              }
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Log Out'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: context.colors.error,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(
        label,
        style: TextStyles.title.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon),
        title: Text(label, style: TextStyles.title),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _TileStatic extends StatelessWidget {
  const _TileStatic({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(label, style: TextStyles.title),
        trailing: Text(value, style: TextStyles.caption),
      ),
    );
  }
}
