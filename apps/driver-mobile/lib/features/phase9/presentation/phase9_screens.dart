import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_sizes.dart';
import '../../../core/network/supabase_client.dart';
import '../../../core/utils/reference_number.dart';
import '../../../core/widgets/feedback/app_empty_state.dart';
import '../../../core/widgets/feedback/app_error_view.dart';
import '../../../core/widgets/feedback/app_snackbar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../profile/data/contact_verifier.dart';
import '../../profile/presentation/widgets/verify_contact_sheet.dart';
import '../providers/driver_application_provider.dart';
import 'verification_photos.dart';

String _date(dynamic value) {
  if (value == null) return '—';
  final parsed = DateTime.tryParse(value.toString());
  if (parsed == null) return value.toString();
  return DateFormat('d MMM yyyy, HH:mm').format(parsed.toLocal());
}

/// A server code (status, type, category) in the app language.
String _statusLabel(dynamic value) => codeLabel(value);

String _userId(WidgetRef ref) {
  final id = ref.read(supabaseProvider).auth.currentUser?.id;
  if (id == null) throw StateError('Sign in again to continue.');
  return id;
}

Future<Map<String, dynamic>> _myProfile(WidgetRef ref) async {
  final client = ref.read(supabaseProvider);
  final row = await client
      .from('profiles')
      .select(
        'id, full_name, display_name, phone, email, default_country_id, preferred_language_id, preferred_currency_id',
      )
      .eq('id', _userId(ref))
      .single();
  return Map<String, dynamic>.from(row);
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(AppSizes.md), child: child),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, this.color});
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyles.caption.copyWith(
          color: tint,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Driver onboarding and verification
// ---------------------------------------------------------------------------
class DriverVerificationStatusScreen extends ConsumerWidget {
  const DriverVerificationStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final application = ref.watch(driverApplicationProvider).value;
    final canEdit = application?.canEdit ?? false;
    final reason = application?.rejectionReason?.trim() ?? '';
    final decided = auth.driverVerificationStatus ?? 'pending';
    // Sent again after a rejection: it is with staff once more.
    final status =
        decided == 'rejected' && (application?.awaitingReview ?? false)
        ? 'pending'
        : decided;
    final verified = status == 'verified';
    final rejected = status == 'rejected';
    final colors = context.colors;
    final tint = verified
        ? colors.secondary
        : rejected
        ? colors.error
        : colors.tertiary;
    final (icon, headline, body) = verified
        ? (
            Icons.verified_rounded,
            tr('You are verified', 'Umethibitishwa'),
            tr(
              'You can go online and take jobs. Keep your documents current to stay eligible.',
              'Unaweza kuingia mtandaoni na kupokea kazi. Hakikisha nyaraka zako ziko hai ili kuendelea kustahili.',
            ),
          )
        : rejected
        ? (
            Icons.report_gmailerrorred_rounded,
            tr('Changes needed', 'Mabadiliko yanahitajika'),
            tr(
              'Your application was not approved. Correct your details and send them again.',
              'Maombi yako hayakuidhinishwa. Rekebisha taarifa zako kisha uzitume tena.',
            ),
          )
        : (
            Icons.hourglass_top_rounded,
            tr('Application in review', 'Maombi yanakaguliwa'),
            tr(
              'SafeShift staff are checking your details. You can go online once they approve them.',
              'Wafanyakazi wa SafeShift wanakagua taarifa zako. Utaweza kuingia mtandaoni wakishaziidhinisha.',
            ),
          );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Verification', 'Uthibitisho'))),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(driverApplicationProvider);
          return ref.read(authProvider.notifier).refreshProfile();
        },
        child: ListView(
          padding: const EdgeInsets.all(AppSizes.lg),
          children: [
            Container(
              padding: const EdgeInsets.all(AppSizes.lg),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppSizes.radiusLg),
              ),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: tint.withValues(alpha: 0.16),
                    child: Icon(icon, size: 34, color: tint),
                  ),
                  const SizedBox(height: AppSizes.md),
                  Text(
                    headline,
                    textAlign: TextAlign.center,
                    style: TextStyles.headline.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: AppSizes.xs),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyles.body.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (rejected && reason.isNotEmpty) ...[
                    const SizedBox(height: AppSizes.sm),
                    Text(
                      reason,
                      textAlign: TextAlign.center,
                      style: TextStyles.title,
                    ),
                  ],
                  const SizedBox(height: AppSizes.lg),
                  _VerificationTimeline(status: status),
                ],
              ),
            ),
            const SizedBox(height: AppSizes.lg),
            Text(
              verified
                  ? tr('Your photos', 'Picha zako')
                  : tr('Needed for approval', 'Zinahitajika kwa idhini'),
              style: TextStyles.title,
            ),
            const SizedBox(height: AppSizes.sm),
            const ProfilePhotoCard(),
            const SizedBox(height: AppSizes.sm),
            const VehiclePhotosCard(),
            const SizedBox(height: AppSizes.lg),
            if (canEdit) ...[
              FilledButton.icon(
                onPressed: () => context.push('/verification/edit'),
                icon: const Icon(Icons.edit_outlined),
                label: Text(tr('Edit my details', 'Hariri taarifa zangu')),
              ),
              const SizedBox(height: AppSizes.sm),
            ],
            OutlinedButton.icon(
              onPressed: () => context.push('/documents'),
              icon: const Icon(Icons.badge_outlined),
              label: Text(tr('View documents', 'Tazama nyaraka')),
            ),
            const SizedBox(height: AppSizes.sm),
            OutlinedButton.icon(
              onPressed: () => context.push('/support'),
              icon: const Icon(Icons.support_agent_rounded),
              label: Text(
                tr(
                  'Contact verification support',
                  'Wasiliana na msaada wa uthibitisho',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Submitted → In review → Approved (or Not approved).
class _VerificationTimeline extends StatelessWidget {
  const _VerificationTimeline({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final decided = status == 'verified' || status == 'rejected';
    final rejected = status == 'rejected';
    final stages = <(String, bool, bool, bool)>[
      // label, done, current, failed
      (tr('Submitted', 'Imetumwa'), true, false, false),
      (tr('In review', 'Inakaguliwa'), decided, !decided, false),
      (
        rejected
            ? tr('Not approved', 'Haijaidhinishwa')
            : tr('Approved', 'Imeidhinishwa'),
        decided,
        false,
        rejected,
      ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stages.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(top: 13),
                color: stages[i].$2 || stages[i].$3
                    ? colors.primary
                    : colors.outlineVariant,
              ),
            ),
          SizedBox(
            width: 76,
            child: Column(
              children: [
                _TimelineDot(
                  done: stages[i].$2,
                  current: stages[i].$3,
                  failed: stages[i].$4,
                ),
                const SizedBox(height: 4),
                Text(
                  stages[i].$1,
                  textAlign: TextAlign.center,
                  style: TextStyles.caption.copyWith(
                    fontWeight: stages[i].$3 ? FontWeight.w700 : null,
                    color: stages[i].$4
                        ? colors.error
                        : colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TimelineDot extends StatelessWidget {
  const _TimelineDot({
    required this.done,
    required this.current,
    required this.failed,
  });
  final bool done;
  final bool current;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = failed ? colors.error : colors.primary;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? color : colors.surface,
        border: Border.all(
          width: 2,
          color: done || current ? color : colors.outlineVariant,
        ),
      ),
      child: done
          ? Icon(
              failed ? Icons.close_rounded : Icons.check_rounded,
              size: 16,
              color: colors.onPrimary,
            )
          : current
          ? Padding(
              padding: const EdgeInsets.all(5),
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// Notification preferences
// ---------------------------------------------------------------------------
class NotificationPreferencesScreen extends ConsumerStatefulWidget {
  const NotificationPreferencesScreen({super.key});

  @override
  ConsumerState<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends ConsumerState<NotificationPreferencesScreen> {
  static const _categories = <String>[
    'job_updates',
    'payment',
    'promotions',
    'safety_alerts',
    'chat',
    'system',
  ];
  static const _channels = <String>['push', 'sms', 'email'];
  final Map<String, bool> _values = {};
  final _quietStart = TextEditingController();
  final _quietEnd = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await ref
          .read(supabaseProvider)
          .from('notification_preferences')
          .select()
          .eq('profile_id', _userId(ref));
      for (final category in _categories) {
        for (final channel in _channels) {
          _values['$category|$channel'] = true;
        }
      }
      for (final row in rows) {
        _values['${row['category']}|${row['channel']}'] =
            row['is_enabled'] == true;
        if (row['quiet_hours_start'] != null) {
          _quietStart.text = row['quiet_hours_start'].toString().substring(
            0,
            5,
          );
        }
        if (row['quiet_hours_end'] != null) {
          _quietEnd.text = row['quiet_hours_end'].toString().substring(0, 5);
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final rows = <Map<String, dynamic>>[];
      for (final category in _categories) {
        for (final channel in _channels) {
          rows.add({
            'profile_id': _userId(ref),
            'category': category,
            'channel': channel,
            'is_enabled': _values['$category|$channel'] ?? true,
            'quiet_hours_start': _quietStart.text.trim().isEmpty
                ? null
                : _quietStart.text.trim(),
            'quiet_hours_end': _quietEnd.text.trim().isEmpty
                ? null
                : _quietEnd.text.trim(),
            'timezone': 'Africa/Dar_es_Salaam',
          });
        }
      }
      await ref
          .read(supabaseProvider)
          .from('notification_preferences')
          .upsert(rows, onConflict: 'profile_id,category,channel');
      if (mounted) {
        AppSnackbar.showSuccess(
          context,
          tr(
            'Notification preferences saved.',
            'Mapendeleo ya arifa yamehifadhiwa.',
          ),
        );
      }
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _quietStart.dispose();
    _quietEnd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Notifications', 'Arifa'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSizes.lg),
              children: [
                AccountInbox(
                  client: ref.watch(supabaseProvider),
                  onOpenTicket: (id) => context.push('/support/$id'),
                ),
                for (final category in _categories) ...[
                  _SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_statusLabel(category), style: TextStyles.title),
                        for (final channel in _channels)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              _statusLabel(channel),
                              style: TextStyles.body,
                            ),
                            value: _values['$category|$channel'] ?? true,
                            onChanged: (value) => setState(
                              () => _values['$category|$channel'] = value,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSizes.sm),
                ],
                _SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Quiet hours', 'Saa za utulivu'),
                        style: TextStyles.title,
                      ),
                      const SizedBox(height: AppSizes.sm),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _quietStart,
                              decoration: InputDecoration(
                                labelText: tr(
                                  'From (HH:mm)',
                                  'Kuanzia (HH:mm)',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSizes.sm),
                          Expanded(
                            child: TextField(
                              controller: _quietEnd,
                              decoration: InputDecoration(
                                labelText: tr('To (HH:mm)', 'Hadi (HH:mm)'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.lg),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(tr('Save preferences', 'Hifadhi mapendeleo')),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Account settings and privacy
// ---------------------------------------------------------------------------
class AccountSettingsScreen extends ConsumerStatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  ConsumerState<AccountSettingsScreen> createState() =>
      _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends ConsumerState<AccountSettingsScreen> {
  final _name = TextEditingController();
  final _display = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await _myProfile(ref);
      _name.text = (profile['full_name'] ?? '').toString();
      _display.text = (profile['display_name'] ?? '').toString();
      _email.text = (profile['email'] ?? '').toString();
      _phone.text = (profile['phone'] ?? '').toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(supabaseProvider)
          .from('profiles')
          .update({
            'full_name': _name.text.trim().isEmpty ? null : _name.text.trim(),
            'display_name': _display.text.trim().isEmpty
                ? null
                : _display.text.trim(),
          })
          .eq('id', _userId(ref));
      if (mounted) {
        AppSnackbar.showSuccess(
          context,
          tr('Profile updated.', 'Wasifu umesasishwa.'),
        );
      }
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeContact({required bool email}) async {
    final value = (email ? _email : _phone).text.trim();
    if (value.isEmpty) return;
    if (!email) {
      final check = checkPhone(value);
      if (!check.isValid) {
        AppSnackbar.showError(
          context,
          check.error ??
              tr(
                'Enter a valid mobile number',
                'Weka namba sahihi ya simu ya mkononi',
              ),
        );
        return;
      }
      // The number changes once the code sent to it is entered.
      await verifyContact(context, ref, ContactKind.phone, check.e164!);
      return;
    }
    try {
      await ref
          .read(supabaseProvider)
          .auth
          .updateUser(UserAttributes(email: value));
      if (mounted) {
        AppSnackbar.showInfo(
          context,
          tr(
            'Check your inbox to confirm the new email.',
            'Angalia barua pepe yako kuthibitisha anwani mpya.',
          ),
        );
      }
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _display.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Account settings', 'Mipangilio ya akaunti')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSizes.lg),
              children: [
                TextField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: tr('Full name', 'Jina kamili'),
                  ),
                ),
                const SizedBox(height: AppSizes.sm),
                TextField(
                  controller: _display,
                  decoration: InputDecoration(
                    labelText: tr('Display name', 'Jina la kuonyesha'),
                  ),
                ),
                const SizedBox(height: AppSizes.sm),
                FilledButton(
                  onPressed: _saving ? null : _saveProfile,
                  child: Text(tr('Save profile', 'Hifadhi wasifu')),
                ),
                const SizedBox(height: AppSizes.lg),
                _SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Contact details', 'Maelezo ya mawasiliano'),
                        style: TextStyles.title,
                      ),
                      const SizedBox(height: AppSizes.sm),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: tr('Email', 'Barua pepe'),
                        ),
                      ),
                      const SizedBox(height: AppSizes.sm),
                      OutlinedButton(
                        onPressed: () => _changeContact(email: true),
                        child: Text(tr('Update email', 'Badilisha barua pepe')),
                      ),
                      const SizedBox(height: AppSizes.md),
                      PhoneNumberField(
                        controller: _phone,
                        label: tr('Phone', 'Simu'),
                      ),
                      const SizedBox(height: AppSizes.sm),
                      OutlinedButton(
                        onPressed: () => _changeContact(email: false),
                        child: Text(tr('Update phone', 'Badilisha simu')),
                      ),
                      const SizedBox(height: AppSizes.sm),
                      Text(
                        tr(
                          'Changing a phone or email triggers re-verification before it becomes active.',
                          'Kubadilisha simu au barua pepe kunahitaji uthibitisho upya kabla ya kuanza kutumika.',
                        ),
                        style: TextStyles.caption.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.md),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: Text(tr('Privacy & data', 'Faragha na data')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings/privacy'),
                ),
              ],
            ),
    );
  }
}

class PrivacyDataScreen extends ConsumerWidget {
  const PrivacyDataScreen({super.key});

  Future<void> _request(
    BuildContext context,
    WidgetRef ref,
    String type,
  ) async {
    try {
      final client = ref.read(supabaseProvider);
      await client.from('data_subject_requests').insert({
        'request_number': generateReferenceNumber('DSR', DateTime.now()),
        'requester_profile_id': _userId(ref),
        'request_type': type,
        'status': 'received',
        'reason': type == 'delete'
            ? 'Driver requested account deletion from mobile app.'
            : 'Driver requested a copy of their data.',
      });
      if (context.mounted) {
        AppSnackbar.showSuccess(
          context,
          type == 'delete'
              ? tr('Deletion request submitted.', 'Ombi la kufuta limetumwa.')
              : tr(
                  'Export request submitted.',
                  'Ombi la nakala ya data limetumwa.',
                ),
        );
      }
    } catch (error) {
      if (context.mounted) AppSnackbar.showError(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Privacy & data', 'Faragha na data'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('data_subject_requests')
            .select('id, request_number, request_type, status, requested_at')
            .eq('requester_profile_id', _userId(ref))
            .order('requested_at', ascending: false),
        builder: (context, snapshot) {
          final rows = snapshot.data ?? const <Map<String, dynamic>>[];
          return ListView(
            padding: const EdgeInsets.all(AppSizes.lg),
            children: [
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Your data rights', 'Haki zako za data'),
                      style: TextStyles.title,
                    ),
                    const SizedBox(height: AppSizes.sm),
                    Text(
                      tr(
                        'Request a copy of your data or ask us to delete your account. Identity is verified before processing.',
                        'Omba nakala ya data yako au tuombe tufute akaunti yako. Utambulisho wako huthibitishwa kabla ya kushughulikiwa.',
                      ),
                      style: TextStyles.body.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSizes.md),
                    FilledButton.icon(
                      onPressed: () => _request(context, ref, 'export'),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(
                        tr('Request data export', 'Omba nakala ya data'),
                      ),
                    ),
                    const SizedBox(height: AppSizes.sm),
                    OutlinedButton.icon(
                      onPressed: () => _request(context, ref, 'delete'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(
                        tr(
                          'Request account deletion',
                          'Omba kufutwa kwa akaunti',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSizes.md),
              Text(tr('Requests', 'Maombi'), style: TextStyles.title),
              const SizedBox(height: AppSizes.sm),
              if (snapshot.connectionState == ConnectionState.waiting)
                const Center(child: CircularProgressIndicator())
              else if (rows.isEmpty)
                AppEmptyState(
                  icon: Icons.privacy_tip_outlined,
                  title: tr('No privacy requests', 'Hakuna maombi ya faragha'),
                  message: tr(
                    'Your export and deletion requests will appear here.',
                    'Maombi yako ya nakala na ya kufuta yataonekana hapa.',
                  ),
                )
              else
                ...rows.map(
                  (row) => Card(
                    child: ListTile(
                      leading: Icon(
                        row['request_type'] == 'delete'
                            ? Icons.delete_outline_rounded
                            : Icons.download_rounded,
                      ),
                      title: Text(row['request_number'].toString()),
                      subtitle: Text(
                        tr(
                          '${_statusLabel(row['request_type'])} · ${_statusLabel(row['status'])}\nRequested ${_date(row['requested_at'])}',
                          '${_statusLabel(row['request_type'])} · ${_statusLabel(row['status'])}\nIliombwa ${_date(row['requested_at'])}',
                        ),
                      ),
                      isThreeLine: true,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Disputes
// ---------------------------------------------------------------------------
class DisputesListScreen extends ConsumerWidget {
  const DisputesListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Disputes', 'Malalamiko'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/disputes/new'),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Open dispute', 'Fungua lalamiko')),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('disputes')
            .select('id, dispute_type, status, summary, created_at, job_id')
            .eq('raised_by', _userId(ref))
            .order('created_at', ascending: false),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return AppErrorView(error: snapshot.error!);
          final rows = snapshot.data ?? const <Map<String, dynamic>>[];
          if (rows.isEmpty) {
            return AppEmptyState(
              icon: Icons.gavel_outlined,
              title: tr('No disputes', 'Hakuna malalamiko'),
              message: tr(
                'Report fare, cargo, damage, delay, or safety concerns here.',
                'Ripoti masuala ya nauli, mzigo, uharibifu, kuchelewa, au usalama hapa.',
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSizes.lg),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSizes.sm),
            itemBuilder: (context, index) {
              final row = rows[index];
              return Card(
                child: ListTile(
                  title: Text(
                    '${_statusLabel(row['dispute_type'])} · ${_statusLabel(row['status'])}',
                  ),
                  subtitle: Text(
                    '${row['summary']}\n${_date(row['created_at'])}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/disputes/${row['id']}'),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class DisputeCreateScreen extends ConsumerStatefulWidget {
  const DisputeCreateScreen({super.key});

  @override
  ConsumerState<DisputeCreateScreen> createState() =>
      _DisputeCreateScreenState();
}

class _DisputeCreateScreenState extends ConsumerState<DisputeCreateScreen> {
  final _summary = TextEditingController();
  final _resolution = TextEditingController();
  String _type = 'fare_dispute';
  String? _jobId;
  XFile? _photo;
  bool _saving = false;

  Future<void> _pick() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
    );
    if (image != null) setState(() => _photo = image);
  }

  Future<void> _submit() async {
    if (_summary.text.trim().length < 5 || _jobId == null) {
      AppSnackbar.showError(
        context,
        tr(
          'Choose a job and describe the issue.',
          'Chagua kazi kisha ueleze tatizo.',
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final client = ref.read(supabaseProvider);
      final dispute = await client
          .from('disputes')
          .insert({
            'job_id': _jobId,
            'raised_by': _userId(ref),
            'raised_by_role': 'driver',
            'dispute_type': _type,
            'status': 'open',
            'priority': 'normal',
            'summary': _summary.text.trim(),
            'requested_resolution': _resolution.text.trim().isEmpty
                ? null
                : _resolution.text.trim(),
          })
          .select('id')
          .single();
      final disputeId = dispute['id'] as String;
      if (_photo != null) {
        final bytes = await _photo!.readAsBytes();
        final path =
            'dispute/$disputeId/${DateTime.now().microsecondsSinceEpoch}.jpg';
        await client.storage
            .from('job-evidence')
            .uploadBinary(
              path,
              bytes,
              fileOptions: const FileOptions(contentType: 'image/jpeg'),
            );
        await client.from('dispute_attachments').insert({
          'dispute_id': disputeId,
          'uploaded_by': _userId(ref),
          'storage_path': path,
          'file_mime_type': 'image/jpeg',
          'file_size_bytes': bytes.length,
        });
      }
      if (!mounted) return;
      context.pushReplacement('/disputes/$disputeId');
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _summary.dispose();
    _resolution.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Open dispute', 'Fungua lalamiko'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('jobs')
            .select('id, status, created_at')
            .eq('driver_id', _userId(ref))
            .order('created_at', ascending: false),
        builder: (context, snapshot) {
          final jobs = snapshot.data ?? const <Map<String, dynamic>>[];
          return ListView(
            padding: const EdgeInsets.all(AppSizes.lg),
            children: [
              DropdownButtonFormField<String>(
                initialValue: _jobId,
                decoration: InputDecoration(labelText: tr('Job *', 'Kazi *')),
                items: jobs
                    .map(
                      (job) => DropdownMenuItem(
                        value: job['id'].toString(),
                        child: Text(
                          '${job['id'].toString().substring(0, 8)} · ${_statusLabel(job['status'])}',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _jobId = value),
              ),
              const SizedBox(height: AppSizes.sm),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: InputDecoration(
                  labelText: tr('Issue type', 'Aina ya tatizo'),
                ),
                items:
                    const [
                          'fare_dispute',
                          'damage',
                          'loss',
                          'delay',
                          'rude_behavior',
                          'no_show',
                          'safety',
                          'other',
                        ]
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(_statusLabel(value)),
                          ),
                        )
                        .toList(),
                onChanged: (value) => setState(() => _type = value ?? _type),
              ),
              const SizedBox(height: AppSizes.sm),
              TextField(
                controller: _summary,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: tr('What happened? *', 'Nini kilitokea? *'),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: AppSizes.sm),
              TextField(
                controller: _resolution,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: tr(
                    'What outcome would you like?',
                    'Ungependa nini kifanyike?',
                  ),
                ),
              ),
              const SizedBox(height: AppSizes.sm),
              OutlinedButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(
                  _photo == null
                      ? tr('Attach a photo', 'Ambatisha picha')
                      : tr('Photo attached', 'Picha imeambatishwa'),
                ),
              ),
              const SizedBox(height: AppSizes.lg),
              FilledButton.icon(
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.send_rounded),
                label: Text(tr('Submit dispute', 'Tuma lalamiko')),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DisputeDetailScreen extends ConsumerStatefulWidget {
  const DisputeDetailScreen({super.key, required this.disputeId});
  final String disputeId;

  @override
  ConsumerState<DisputeDetailScreen> createState() =>
      _DisputeDetailScreenState();
}

class _DisputeDetailScreenState extends ConsumerState<DisputeDetailScreen> {
  final _message = TextEditingController();
  bool _sending = false;

  Future<void> _send() async {
    if (_message.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(supabaseProvider).from('dispute_messages').insert({
        'dispute_id': widget.disputeId,
        'sender_profile_id': _userId(ref),
        'message': _message.text.trim(),
      });
      _message.clear();
      setState(() {});
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.read(supabaseProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Dispute', 'Lalamiko'))),
      body: FutureBuilder<Map<String, dynamic>>(
        future: client
            .from('disputes')
            .select('*, dispute_messages(*), dispute_attachments(*)')
            .eq('id', widget.disputeId)
            .single(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return AppErrorView(error: snapshot.error!);
          final dispute = snapshot.data!;
          final messages = (dispute['dispute_messages'] as List?) ?? const [];
          final attachments =
              (dispute['dispute_attachments'] as List?) ?? const [];
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSizes.lg),
                  children: [
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _statusLabel(dispute['dispute_type']),
                                  style: TextStyles.title.copyWith(
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              _Pill(
                                label: _statusLabel(dispute['status']),
                                color: context.colors.tertiary,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSizes.sm),
                          Text(
                            dispute['summary'].toString(),
                            style: TextStyles.body,
                          ),
                          if (dispute['requested_resolution'] != null) ...[
                            const SizedBox(height: AppSizes.sm),
                            Text(
                              tr(
                                'Requested: ${dispute['requested_resolution']}',
                                'Ombi: ${dispute['requested_resolution']}',
                              ),
                              style: TextStyles.caption.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (attachments.isNotEmpty) ...[
                      const SizedBox(height: AppSizes.md),
                      Text(tr('Evidence', 'Ushahidi'), style: TextStyles.title),
                      ...attachments.map(
                        (attachment) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.photo_outlined),
                          title: Text(
                            attachment['storage_path']
                                .toString()
                                .split('/')
                                .last,
                            style: TextStyles.body,
                          ),
                          subtitle: Text(
                            _date(attachment['created_at']),
                            style: TextStyles.caption,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSizes.md),
                    Text(
                      tr('Conversation', 'Mazungumzo'),
                      style: TextStyles.title,
                    ),
                    const SizedBox(height: AppSizes.sm),
                    if (messages.isEmpty)
                      Text(
                        tr('No messages yet.', 'Bado hakuna ujumbe.'),
                        style: TextStyles.body.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      )
                    else
                      ...messages.map(
                        (message) => Align(
                          alignment:
                              message['sender_profile_id'] == _userId(ref)
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: AppSizes.sm),
                            padding: const EdgeInsets.all(AppSizes.sm),
                            constraints: const BoxConstraints(maxWidth: 300),
                            decoration: BoxDecoration(
                              color:
                                  message['sender_profile_id'] == _userId(ref)
                                  ? context.colors.primaryContainer
                                  : context.colors.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: context.colors.outlineVariant,
                              ),
                            ),
                            child: Text(
                              message['message'].toString(),
                              style: TextStyles.body,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _message,
                          decoration: InputDecoration(
                            hintText: tr('Add a message', 'Ongeza ujumbe'),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSizes.sm),
                      IconButton.filled(
                        onPressed: _sending ? null : _send,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Support tickets
// ---------------------------------------------------------------------------
class SupportHomeScreen extends ConsumerWidget {
  const SupportHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Support', 'Msaada'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/support/new'),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('New ticket', 'Tiketi mpya')),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('support_tickets')
            .select(
              'id, ticket_number, subject, status, priority, created_at, support_categories(name)',
            )
            .eq('opened_by', _userId(ref))
            .order('created_at', ascending: false),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return AppErrorView(error: snapshot.error!);
          final rows = snapshot.data ?? const <Map<String, dynamic>>[];
          if (rows.isEmpty) {
            return AppEmptyState(
              icon: Icons.support_agent_rounded,
              title: tr('No support tickets', 'Hakuna tiketi za msaada'),
              message: tr(
                'Open a ticket for verification, payment, app, or trip issues.',
                'Fungua tiketi kwa masuala ya uthibitisho, malipo, programu, au safari.',
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSizes.lg),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSizes.sm),
            itemBuilder: (context, index) {
              final row = rows[index];
              final category = row['support_categories'] as Map?;
              return Card(
                child: ListTile(
                  title: Text(row['subject'].toString()),
                  subtitle: Text(
                    '${row['ticket_number']} · ${category?['name'] ?? 'Support'} · ${_statusLabel(row['status'])}\n${_date(row['created_at'])}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/support/${row['id']}'),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class SupportCreateScreen extends ConsumerStatefulWidget {
  const SupportCreateScreen({super.key});

  @override
  ConsumerState<SupportCreateScreen> createState() =>
      _SupportCreateScreenState();
}

class _SupportCreateScreenState extends ConsumerState<SupportCreateScreen> {
  final _subject = TextEditingController();
  final _message = TextEditingController();
  String? _categoryId;
  bool _saving = false;

  Future<void> _submit() async {
    if (_categoryId == null ||
        _subject.text.trim().isEmpty ||
        _message.text.trim().isEmpty) {
      AppSnackbar.showError(
        context,
        tr(
          'Choose a category and fill in the subject and message.',
          'Chagua aina kisha ujaze kichwa na ujumbe.',
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final client = ref.read(supabaseProvider);
      final profile = await _myProfile(ref);
      final ticket = await client
          .from('support_tickets')
          .insert({
            'country_id': profile['default_country_id'],
            'ticket_number': generateReferenceNumber('TKT', DateTime.now()),
            'opened_by': _userId(ref),
            'category_id': _categoryId,
            'subject': _subject.text.trim(),
            'status': 'open',
            'priority': 'normal',
          })
          .select('id')
          .single();
      await client.from('support_ticket_messages').insert({
        'ticket_id': ticket['id'],
        'sender_profile_id': _userId(ref),
        'message': _message.text.trim(),
      });
      if (!mounted) return;
      context.pushReplacement('/support/${ticket['id']}');
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New support ticket', 'Tiketi mpya ya msaada')),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('support_categories')
            .select('id, name, description')
            .eq('is_active', true)
            .order('display_order'),
        builder: (context, snapshot) {
          final categories = snapshot.data ?? const <Map<String, dynamic>>[];
          return ListView(
            padding: const EdgeInsets.all(AppSizes.lg),
            children: [
              DropdownButtonFormField<String>(
                initialValue: _categoryId,
                decoration: InputDecoration(
                  labelText: tr('Category *', 'Aina *'),
                ),
                items: categories
                    .map(
                      (category) => DropdownMenuItem(
                        value: category['id'].toString(),
                        child: Text(category['name'].toString()),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _categoryId = value),
              ),
              const SizedBox(height: AppSizes.sm),
              TextField(
                controller: _subject,
                decoration: InputDecoration(
                  labelText: tr('Subject *', 'Kichwa *'),
                ),
              ),
              const SizedBox(height: AppSizes.sm),
              TextField(
                controller: _message,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: tr('Describe the issue *', 'Eleza tatizo *'),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: AppSizes.lg),
              FilledButton.icon(
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.send_rounded),
                label: Text(tr('Create ticket', 'Unda tiketi')),
              ),
            ],
          );
        },
      ),
    );
  }
}

class SupportDetailScreen extends ConsumerStatefulWidget {
  const SupportDetailScreen({super.key, required this.ticketId});
  final String ticketId;

  @override
  ConsumerState<SupportDetailScreen> createState() =>
      _SupportDetailScreenState();
}

class _SupportDetailScreenState extends ConsumerState<SupportDetailScreen> {
  final _message = TextEditingController();
  bool _sending = false;

  Future<void> _reply() async {
    if (_message.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(supabaseProvider).from('support_ticket_messages').insert({
        'ticket_id': widget.ticketId,
        'sender_profile_id': _userId(ref),
        'message': _message.text.trim(),
      });
      _message.clear();
      setState(() {});
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ticket', 'Tiketi'))),
      body: FutureBuilder<Map<String, dynamic>>(
        future: ref
            .read(supabaseProvider)
            .from('support_tickets')
            .select('*, support_categories(name), support_ticket_messages(*)')
            .eq('id', widget.ticketId)
            .single(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return AppErrorView(error: snapshot.error!);
          final ticket = snapshot.data!;
          final messages =
              (ticket['support_ticket_messages'] as List?) ?? const [];
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSizes.lg),
                  children: [
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ticket['subject'].toString(),
                            style: TextStyles.title.copyWith(fontSize: 16),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${ticket['ticket_number']} · ${(ticket['support_categories'] as Map?)?['name'] ?? 'Support'}',
                            style: TextStyles.caption.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSizes.sm),
                          _Pill(
                            label: _statusLabel(ticket['status']),
                            color: context.colors.tertiary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSizes.md),
                    ...messages.map(
                      (message) => Align(
                        alignment: message['sender_profile_id'] == _userId(ref)
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: AppSizes.sm),
                          padding: const EdgeInsets.all(AppSizes.sm),
                          constraints: const BoxConstraints(maxWidth: 300),
                          decoration: BoxDecoration(
                            color: message['sender_profile_id'] == _userId(ref)
                                ? context.colors.primaryContainer
                                : context.colors.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: context.colors.outlineVariant,
                            ),
                          ),
                          child: Text(
                            message['message'].toString(),
                            style: TextStyles.body,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _message,
                          decoration: InputDecoration(
                            hintText: tr('Reply to support', 'Jibu msaada'),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSizes.sm),
                      IconButton.filled(
                        onPressed: _sending ? null : _reply,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Safety: emergency contacts, trip sharing, SOS
// ---------------------------------------------------------------------------
class EmergencyContactsScreen extends ConsumerWidget {
  const EmergencyContactsScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final relation = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      // SOS alerts go out by SMS, so the contact must be a valid mobile.
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('Add emergency contact', 'Ongeza mtu wa dharura')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: tr('Name', 'Jina')),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: AppSizes.sm),
                PhoneNumberField(
                  controller: phone,
                  label: tr('Mobile number', 'Namba ya simu ya mkononi'),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: AppSizes.sm),
                TextField(
                  controller: relation,
                  decoration: InputDecoration(
                    labelText: tr('Relationship', 'Uhusiano'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', 'Ghairi')),
            ),
            FilledButton(
              onPressed:
                  name.text.trim().isNotEmpty && checkPhone(phone.text).isValid
                  ? () => Navigator.pop(context, true)
                  : null,
              child: Text(tr('Save', 'Hifadhi')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await ref.read(supabaseProvider).from('emergency_contacts').insert({
        'profile_id': _userId(ref),
        'name': name.text.trim(),
        'phone': normalizePhone(phone.text),
        'relationship': relation.text.trim().isEmpty
            ? null
            : relation.text.trim(),
        'notify_on_trip_start': true,
        'notify_on_sos': true,
      });
      if (context.mounted) {
        AppSnackbar.showSuccess(
          context,
          tr('Emergency contact added.', 'Mtu wa dharura ameongezwa.'),
        );
      }
    } catch (error) {
      if (context.mounted) AppSnackbar.showError(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Emergency contacts', 'Watu wa dharura'))),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _add(context, ref),
        child: const Icon(Icons.add_rounded),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: ref
            .read(supabaseProvider)
            .from('emergency_contacts')
            .select()
            .eq('profile_id', _userId(ref))
            .order('is_primary', ascending: false),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return AppErrorView(error: snapshot.error!);
          final rows = snapshot.data ?? const <Map<String, dynamic>>[];
          if (rows.isEmpty) {
            return AppEmptyState(
              icon: Icons.emergency_outlined,
              title: tr('No emergency contacts', 'Hakuna watu wa dharura'),
              message: tr(
                'Add someone SafeShift can notify when you start a trip or raise an SOS.',
                'Ongeza mtu ambaye SafeShift itamjulisha ukianza safari au ukipiga SOS.',
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSizes.lg),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSizes.sm),
            itemBuilder: (context, index) {
              final row = rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.contact_emergency_outlined),
                  title: Text(row['name'].toString()),
                  subtitle: Text(
                    tr(
                      '${row['phone']} · ${row['relationship'] ?? 'Contact'}\nSOS: ${row['notify_on_sos'] == true ? 'on' : 'off'} · Trip start: ${row['notify_on_trip_start'] == true ? 'on' : 'off'}',
                      '${row['phone']} · ${row['relationship'] ?? 'Mtu'}\nSOS: ${row['notify_on_sos'] == true ? 'imewashwa' : 'imezimwa'} · Safari ikianza: ${row['notify_on_trip_start'] == true ? 'imewashwa' : 'imezimwa'}',
                    ),
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      await ref
                          .read(supabaseProvider)
                          .from('emergency_contacts')
                          .delete()
                          .eq('id', row['id']);
                      if (context.mounted) {
                        context.pushReplacement('/safety/contacts');
                      }
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

Future<void> shareTrip(
  BuildContext context,
  WidgetRef ref,
  String jobId,
) async {
  try {
    final client = ref.read(supabaseProvider);
    String? url;
    try {
      final response = await client.functions.invoke(
        'create-trip-share-token',
        body: {'job_id': jobId},
      );
      final data = response.data;
      if (data is Map && data['share_url'] != null) {
        url = data['share_url'].toString();
      }
    } catch (_) {
      final data = await client.rpc(
        'create_trip_share_token',
        params: {'p_job_id': jobId},
      );
      final row = data is List && data.isNotEmpty ? data.first : data;
      if (row is Map && row['token'] != null) {
        url = 'http://localhost:3001/trip/${row['token']}';
      }
    }
    if (url == null) throw StateError('Could not create a tracking link.');
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Trip link ready', 'Kiungo cha safari kiko tayari')),
          content: Text(
            tr(
              'Copied to clipboard. Anyone with this link can see live trip status for 24 hours.\n\n$url',
              'Kimenakiliwa. Yeyote mwenye kiungo hiki anaweza kuona hali ya safari moja kwa moja kwa saa 24.\n\n$url',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Done', 'Imekamilika')),
            ),
          ],
        ),
      );
    }
  } catch (error) {
    if (context.mounted) AppSnackbar.showError(context, error.toString());
  }
}

Future<void> raiseSos(BuildContext context, WidgetRef ref, String jobId) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Raise SOS?', 'Piga SOS?')),
      content: Text(
        tr(
          'SafeShift will alert your emergency contacts and the on-call safety team. Only use this in a genuine emergency.',
          'SafeShift itawajulisha watu wako wa dharura na timu ya usalama iliyo zamu. Tumia hii tu katika dharura halisi.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Cancel', 'Ghairi')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.error,
            foregroundColor: context.colors.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Raise SOS', 'Piga SOS')),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    final client = ref.read(supabaseProvider);
    final alert = await client
        .from('trip_alerts')
        .insert({
          'job_id': jobId,
          'profile_id': _userId(ref),
          'alert_type': 'sos',
          'status': 'open',
          'details': 'SOS raised from the driver app during an active trip.',
        })
        .select('id')
        .single();
    try {
      await client.functions.invoke(
        'sos_alert',
        body: {'alert_id': alert['id']},
      );
    } catch (_) {
      // The alert remains visible to on-call staff if the function is offline.
    }
    if (context.mounted) {
      AppSnackbar.showSuccess(
        context,
        tr(
          'SOS raised. Safety team and emergency contacts notified.',
          'SOS imepigwa. Timu ya usalama na watu wa dharura wamejulishwa.',
        ),
      );
    }
  } catch (error) {
    if (context.mounted) AppSnackbar.showError(context, error.toString());
  }
}
