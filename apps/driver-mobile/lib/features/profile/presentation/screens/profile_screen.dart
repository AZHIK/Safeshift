import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:safeshift_shared/safeshift_shared.dart'
    show formatDarEsSalaamDateTime, languageName, showLanguageSheet, tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/l10n/app_locale.dart';
import '../../../../core/network/supabase_client.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/cards/info_card.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../features/auth/providers/auth_provider.dart';
import '../../../phase9/domain/driver_application.dart';
import '../../../phase9/providers/driver_application_provider.dart';
import '../../../vehicle/presentation/widgets/make_model_fields.dart';
import '../../../vehicle/providers/vehicle_provider.dart';
import '../../data/contact_verifier.dart';
import '../../providers/profile_provider.dart';
import '../widgets/verify_contact_sheet.dart';

/// Pushed route: driver profile with links to vehicle/documents/ratings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final driverAsync = ref.watch(driverProfileStateProvider);
    final driver = driverAsync.value;

    if (driverAsync.isLoading && driver == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Profile', 'Wasifu'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (driverAsync.hasError && driver == null) {
      final failure = ErrorHandler.map(
        driverAsync.error!,
        stackTrace: driverAsync.stackTrace,
      );
      return Scaffold(
        appBar: AppBar(title: Text(tr('Profile', 'Wasifu'))),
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
                child: Text(tr('Try again', 'Jaribu tena')),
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
        appBar: AppBar(title: Text(tr('Profile', 'Wasifu'))),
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
              Text(
                tr('No profile yet', 'Bado hakuna wasifu'),
                textAlign: TextAlign.center,
                style: TextStyles.headline,
              ),
              const SizedBox(height: AppSizes.xs),
              Text(
                tr(
                  'Complete your profile to start driving.',
                  'Kamilisha wasifu wako ili uanze kuendesha.',
                ),
                textAlign: TextAlign.center,
                style: TextStyles.body.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSizes.md),
              FilledButton.icon(
                onPressed: () => context.go('/driver-onboarding'),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(tr('Continue onboarding', 'Endelea na usajili')),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Profile', 'Wasifu'))),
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
                          if (driver.verified) const _VerifiedBadge(),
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
                            tr(
                              ' ${driver.rating.toStringAsFixed(1)} · ${driver.completedTrips} trips',
                              ' ${driver.rating.toStringAsFixed(1)} · safari ${driver.completedTrips}',
                            ),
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
          _SectionTitle(tr('Personal details', 'Taarifa binafsi')),
          _DetailCard(
            rows: [
              _Detail(
                Icons.phone_outlined,
                tr('Phone', 'Simu'),
                driver.phone.isEmpty ? null : driver.phone,
                verified: driver.phone.isEmpty ? null : driver.phoneVerified,
                onTap: driver.phone.isEmpty || driver.phoneVerified
                    ? null
                    : () => verifyContact(
                        context,
                        ref,
                        ContactKind.phone,
                        driver.phone,
                      ),
              ),
              if (driver.email.isNotEmpty)
                _Detail(
                  Icons.mail_outline_rounded,
                  tr('Email', 'Barua pepe'),
                  driver.email,
                  verified: driver.emailVerified,
                  onTap: driver.emailVerified
                      ? null
                      : () => verifyContact(
                          context,
                          ref,
                          ContactKind.email,
                          driver.email,
                        ),
                ),
              _Detail(
                Icons.translate_rounded,
                tr('Language', 'Lugha'),
                languageName(ref.watch(appLocaleProvider).languageCode),
                onTap: () => showLanguageSheet(
                  context,
                  selected: ref.read(appLocaleProvider).languageCode,
                  onChanged: ref.read(appLocaleProvider.notifier).choose,
                ),
              ),
              _Detail(
                Icons.gavel_rounded,
                tr('Terms accepted', 'Masharti yamekubaliwa'),
                _when(driver.termsAcceptedAt),
              ),
              _Detail(
                Icons.privacy_tip_outlined,
                tr('Privacy policy accepted', 'Sera ya faragha imekubaliwa'),
                _when(driver.privacyAcceptedAt),
              ),
              _Detail(
                Icons.login_rounded,
                tr('Last sign-in', 'Kuingia mara ya mwisho'),
                _when(driver.lastLoginAt),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('Your vehicle', 'Gari lako')),
          const _VehicleDetails(),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('Driver', 'Dereva')),
          if (ref.watch(driverApplicationProvider).value?.canEdit ?? false)
            _Tile(
              icon: Icons.edit_outlined,
              label: tr('Edit my details', 'Hariri taarifa zangu'),
              onTap: () => context.push('/verification/edit'),
            ),
          _Tile(
            icon: Icons.local_shipping_outlined,
            label: tr('Vehicle', 'Gari'),
            onTap: () => context.push('/vehicle'),
          ),
          _Tile(
            icon: Icons.badge_outlined,
            label: tr('Documents', 'Nyaraka'),
            onTap: () => context.push('/documents'),
          ),
          _Tile(
            icon: Icons.star_outline_rounded,
            label: tr('Ratings', 'Tathmini'),
            onTap: () => context.push('/ratings'),
          ),
          _Tile(
            icon: Icons.verified_user_outlined,
            label: tr('Verification status', 'Hali ya uthibitisho'),
            onTap: () => context.push('/verification'),
          ),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('Account', 'Akaunti')),
          _Tile(
            icon: Icons.manage_accounts_outlined,
            label: tr('Account Settings', 'Mipangilio ya Akaunti'),
            onTap: () => context.push('/settings/account'),
          ),
          _Tile(
            icon: Icons.notifications_none_rounded,
            label: tr('Notifications', 'Arifa'),
            onTap: () => context.push('/settings/notifications'),
          ),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('Safety', 'Usalama')),
          _Tile(
            icon: Icons.contact_emergency_outlined,
            label: tr('Emergency Contacts', 'Watu wa Dharura'),
            onTap: () => context.push('/safety/contacts'),
          ),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('Support', 'Msaada')),
          _Tile(
            icon: Icons.gavel_outlined,
            label: tr('Disputes', 'Malalamiko'),
            onTap: () => context.push('/disputes'),
          ),
          _Tile(
            icon: Icons.headset_mic_outlined,
            label: tr('Contact Support', 'Wasiliana na Msaada'),
            onTap: () => context.push('/support'),
          ),
          _Tile(
            icon: Icons.description_outlined,
            label: tr('Terms & Privacy', 'Masharti na Faragha'),
            onTap: () => context.push('/settings/privacy'),
          ),
          const SizedBox(height: AppSizes.sm),
          _SectionTitle(tr('About', 'Kuhusu')),
          _TileStatic(
            label: tr('App version', 'Toleo la programu'),
            value: 'v0.1.0',
          ),
          const SizedBox(height: AppSizes.lg),
          OutlinedButton.icon(
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(tr('Log out?', 'Utoke?')),
                  content: Text(
                    tr(
                      'You will need to sign in again to drive.',
                      'Utahitaji kuingia tena ili kuendesha.',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(tr('Cancel', 'Ghairi')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(tr('Log out', 'Toka')),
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
            label: Text(tr('Log Out', 'Toka')),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: context.colors.error,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _when(DateTime? value) =>
    value == null ? null : formatDarEsSalaamDateTime(value);

/// The green "Verified" badge, for the driver and for their contacts.
class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_rounded, size: 14, color: green),
          const SizedBox(width: 4),
          Text(
            tr('Verified', 'Imethibitishwa'),
            style: TextStyles.caption.copyWith(
              color: green,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// One labelled value; a missing value reads "Not added".
class _Detail {
  const _Detail(this.icon, this.label, this.value, {this.onTap, this.verified});

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;

  /// For a contact: confirmed, or still to verify by tapping the row.
  final bool? verified;
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.rows});

  final List<_Detail> rows;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          for (final row in rows)
            ListTile(
              dense: true,
              leading: Icon(row.icon),
              title: Text(
                row.label,
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              subtitle: Text(
                row.value ?? tr('Not added', 'Haijaongezwa'),
                style: TextStyles.title.copyWith(
                  color: row.value == null
                      ? context.colors.onSurfaceVariant
                      : null,
                ),
              ),
              trailing: row.verified == true
                  ? const _VerifiedBadge()
                  : row.verified == false
                  ? Text(
                      tr('Verify', 'Thibitisha'),
                      style: TextStyles.title.copyWith(
                        color: context.colors.primary,
                      ),
                    )
                  : row.onTap == null
                  ? null
                  : const Icon(Icons.chevron_right_rounded),
              onTap: row.onTap,
            ),
        ],
      ),
    );
  }
}

/// The driver's current vehicle, with make and model editable here.
class _VehicleDetails extends ConsumerWidget {
  const _VehicleDetails();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicleAsync = ref.watch(vehicleStateProvider);
    final vehicle = vehicleAsync.value;
    if (vehicle == null) {
      return _DetailCard(
        rows: [
          _Detail(
            Icons.local_shipping_outlined,
            tr('Vehicle', 'Gari'),
            vehicleAsync.isLoading
                ? tr('Loading…', 'Inapakia…')
                : tr('No vehicle assigned yet.', 'Bado hujapangiwa gari.'),
          ),
        ],
      );
    }
    final makeModel = [
      vehicle.make,
      vehicle.model,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
    return _DetailCard(
      rows: [
        _Detail(
          Icons.category_outlined,
          tr('Type', 'Aina'),
          vehicle.vehicleType,
        ),
        _Detail(
          Icons.directions_car_outlined,
          tr('Make & model', 'Mtengenezaji na modeli'),
          makeModel.isEmpty ? null : makeModel,
          // Once staff have checked the vehicle, only blanks can be filled.
          onTap:
              isEditableStatus(vehicle.verificationStatus) ||
                  vehicle.make == null ||
                  vehicle.model == null
              ? () => _editMakeModel(
                  context,
                  ref,
                  vehicle.id,
                  vehicle.vehicleTypeId,
                )
              : null,
        ),
        _Detail(
          Icons.pin_outlined,
          tr('Plate number', 'Namba ya usajili'),
          vehicle.registrationNumber.isEmpty
              ? null
              : vehicle.registrationNumber,
        ),
        _Detail(
          Icons.event_outlined,
          tr('Year', 'Mwaka'),
          vehicle.year?.toString(),
        ),
        _Detail(Icons.palette_outlined, tr('Colour', 'Rangi'), vehicle.color),
        _Detail(
          Icons.scale_outlined,
          tr('Capacity', 'Uwezo wa kubeba'),
          vehicle.capacityKg == null ? null : '${vehicle.capacityKg} kg',
        ),
      ],
    );
  }

  Future<void> _editMakeModel(
    BuildContext context,
    WidgetRef ref,
    String vehicleId,
    String? vehicleTypeId,
  ) async {
    final client = ref.read(supabaseProvider);
    String? makeId;
    String? modelId;
    try {
      final current = await client
          .from('vehicles')
          .select('make_id, model_id')
          .eq('id', vehicleId)
          .maybeSingle();
      makeId = current?['make_id'] as String?;
      modelId = current?['model_id'] as String?;
    } catch (error, stack) {
      if (context.mounted) {
        AppSnackbar.showError(
          context,
          ErrorHandler.map(error, stackTrace: stack).message,
        );
      }
      return;
    }
    if (!context.mounted) return;
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            AppSizes.lg,
            0,
            AppSizes.lg,
            MediaQuery.viewInsetsOf(sheetContext).bottom + AppSizes.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Make & model', 'Mtengenezaji na modeli'),
                style: TextStyles.headline,
              ),
              const SizedBox(height: AppSizes.md),
              MakeModelFields(
                client: client,
                vehicleTypeId: vehicleTypeId,
                makeId: makeId,
                modelId: modelId,
                onChanged: (make, model) => setSheetState(() {
                  makeId = make;
                  modelId = model;
                }),
              ),
              const SizedBox(height: AppSizes.md),
              FilledButton(
                onPressed: makeId == null
                    ? null
                    : () => Navigator.pop(sheetContext, true),
                child: Text(tr('Save', 'Hifadhi')),
              ),
            ],
          ),
        ),
      ),
    );
    if (save != true || makeId == null) return;
    try {
      await client
          .from('vehicles')
          .update({'make_id': makeId, 'model_id': modelId})
          .eq('id', vehicleId)
          .select('id')
          .single();
      await ref.read(vehicleStateProvider.notifier).refresh();
      if (context.mounted) {
        AppSnackbar.showSuccess(
          context,
          tr('Vehicle details saved.', 'Taarifa za gari zimehifadhiwa.'),
        );
      }
    } catch (error, stack) {
      if (!context.mounted) return;
      AppSnackbar.showError(
        context,
        error is PostgrestException && error.code == 'PGRST116'
            ? tr(
                'Only the vehicle owner can change these details.',
                'Ni mmiliki wa gari tu anayeweza kubadilisha taarifa hizi.',
              )
            : error is PostgrestException && error.code == '42501'
            ? tr(
                'SafeShift has already checked this vehicle. Contact support to change its details.',
                'SafeShift imeshakagua gari hili. Wasiliana na msaada kubadilisha taarifa zake.',
              )
            : ErrorHandler.map(error, stackTrace: stack).message,
      );
    }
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
