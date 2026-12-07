import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart'
    show languageName, showLanguageSheet, tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/l10n/app_locale.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../widgets/profile_header.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Log out?', 'Utoke?')),
        content: Text(
          tr(
            'You can sign back in with your phone number.',
            'Unaweza kuingia tena kwa namba yako ya simu.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Ghairi')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Log Out', 'Toka')),
          ),
        ],
      ),
    );
    if (shouldSignOut == true) {
      ref.read(authProvider.notifier).signOut();
      if (context.mounted) context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final language = ref.watch(appLocaleProvider).languageCode;
    // Bottom inset clears the translucent bottom nav (extendBody:true).
    final bottomInset =
        MediaQuery.paddingOf(context).bottom + kBottomNavigationBarHeight + 28;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Profile', 'Wasifu'))),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSizes.lg,
          AppSizes.md,
          AppSizes.lg,
          bottomInset,
        ),
        children: <Widget>[
          ProfileHeader(
            profile: profile,
            onEdit: () => context.push('/settings/account'),
          ),
          const SizedBox(height: AppSizes.lg),
          _ProfileSection(
            title: tr('Account', 'Akaunti'),
            items: <_ProfileItem>[
              _ProfileItem(
                icon: Icons.manage_accounts_outlined,
                title: tr('Account Settings', 'Mipangilio ya Akaunti'),
                onTap: () => context.push('/settings/account'),
              ),
              _ProfileItem(
                icon: Icons.payments_outlined,
                title: tr('Payment Methods', 'Njia za Malipo'),
                onTap: () => AppSnackbar.showInfo(
                  context,
                  tr(
                    'Payment methods are managed by SafeShift support.',
                    'Njia za malipo husimamiwa na msaada wa SafeShift.',
                  ),
                ),
              ),
              _ProfileItem(
                icon: Icons.bookmark_border_rounded,
                title: tr('Saved Addresses', 'Anwani Zilizohifadhiwa'),
                onTap: () => AppSnackbar.showInfo(
                  context,
                  tr(
                    'Saved addresses are available during booking.',
                    'Anwani zilizohifadhiwa zinapatikana wakati wa kuagiza.',
                  ),
                ),
              ),
              _ProfileItem(
                icon: Icons.translate_rounded,
                title: tr('Language', 'Lugha'),
                trailing: languageName(language),
                onTap: () => showLanguageSheet(
                  context,
                  selected: language,
                  onChanged: ref.read(appLocaleProvider.notifier).choose,
                ),
              ),
              _ProfileItem(
                icon: Icons.notifications_none_rounded,
                title: tr('Notifications', 'Arifa'),
                onTap: () => context.push('/settings/notifications'),
              ),
              _ProfileItem(
                icon: Icons.business_center_outlined,
                title: tr(
                  'Business & Recurring Jobs',
                  'Biashara na Kazi Zinazojirudia',
                ),
                onTap: () => context.push('/business'),
              ),
              _ProfileItem(
                icon: Icons.star_outline_rounded,
                title: tr('Ratings & Reviews', 'Tathmini na Maoni'),
                onTap: () => context.push('/reviews'),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.md),
          _ProfileSection(
            title: tr('Safety', 'Usalama'),
            items: <_ProfileItem>[
              _ProfileItem(
                icon: Icons.contact_emergency_outlined,
                title: tr('Emergency Contacts', 'Watu wa Dharura'),
                onTap: () => context.push('/safety/contacts'),
              ),
              _ProfileItem(
                icon: Icons.shield_outlined,
                title: tr(
                  'Safety & Trip Sharing',
                  'Usalama na Kushiriki Safari',
                ),
                onTap: () => context.push('/safety/contacts'),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.md),
          _ProfileSection(
            title: tr('Support', 'Msaada'),
            items: <_ProfileItem>[
              _ProfileItem(
                icon: Icons.gavel_outlined,
                title: tr('Disputes', 'Malalamiko'),
                onTap: () => context.push('/disputes'),
              ),
              _ProfileItem(
                icon: Icons.support_agent_rounded,
                title: tr('Contact Support', 'Wasiliana na Msaada'),
                onTap: () => context.push('/support'),
              ),
              _ProfileItem(
                icon: Icons.description_outlined,
                title: tr('Terms & Privacy', 'Masharti na Faragha'),
                onTap: () => context.push('/settings/privacy'),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.md),
          _ProfileSection(
            title: tr('About', 'Kuhusu'),
            items: <_ProfileItem>[
              _ProfileItem(
                icon: Icons.info_outline_rounded,
                title: tr('App Version', 'Toleo la Programu'),
                trailing: 'v0.1.0',
              ),
            ],
          ),
          const SizedBox(height: AppSizes.lg),
          SizedBox(
            height: AppSizes.buttonHeight,
            child: FilledButton.icon(
              onPressed: () => _signOut(context, ref),
              icon: const Icon(Icons.logout_rounded),
              label: Text(tr('Log Out', 'Toka')),
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.error,
                foregroundColor: context.colors.onError,
                minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileItem {
  const _ProfileItem({
    required this.icon,
    required this.title,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String? trailing;
  final VoidCallback? onTap;
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({required this.title, required this.items});
  final String title;
  final List<_ProfileItem> items;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: AppSizes.xs),
        child: Text(title, style: TextStyles.title),
      ),
      Card(
        child: Column(
          children: <Widget>[
            for (var i = 0; i < items.length; i++) ...<Widget>[
              ListTile(
                leading: Icon(items[i].icon, color: context.colors.primary),
                title: Text(
                  items[i].title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: items[i].trailing == null
                    ? Icon(
                        Icons.chevron_right_rounded,
                        color: context.colors.onSurfaceVariant,
                      )
                    : Text(
                        items[i].trailing!,
                        style: TextStyles.caption.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                onTap: items[i].onTap,
                dense: true,
              ),
              if (i < items.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 12,
                  endIndent: 12,
                  color: context.colors.outlineVariant.withValues(alpha: 0.7),
                ),
            ],
          ],
        ),
      ),
    ],
  );
}
