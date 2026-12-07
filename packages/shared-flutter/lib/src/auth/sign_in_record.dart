import 'package:supabase/supabase.dart';

import '../l10n/language_picker.dart';

/// Version of the Terms of Service and Privacy Policy people accept on the
/// sign-in screen ("By continuing, you agree to our Terms and Privacy
/// Policy"). Bump it when either document changes.
const String currentLegalVersion = '2026-01';

/// Records a completed sign-in on the person's profile:
///
/// * `last_login_at` is set to now;
/// * the first time, the Terms and Privacy Policy accepted on the sign-in
///   screen are stored (`terms_accepted_at`, `privacy_accepted_at`) and
///   logged as consent records;
/// * the app language is saved as the preferred language.
///
/// Best effort: a failure here must never block signing in.
///
/// With [newSignIn] false (a session restored at app start) nothing is
/// accepted on the person's behalf: only a missing `last_login_at` is set and
/// the language saved. Terms are recorded only when the person has just gone
/// through the sign-in screen that shows them.
Future<void> recordSignIn(
  SupabaseClient client, {
  String? language,
  bool newSignIn = true,
}) async {
  final now = DateTime.now().toUtc().toIso8601String();
  try {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return;
    final row = await client
        .from('profiles')
        .select('terms_accepted_at, privacy_accepted_at, last_login_at')
        .eq('id', userId)
        .maybeSingle();
    final update = <String, dynamic>{
      if (newSignIn || (row != null && row['last_login_at'] == null))
        'last_login_at': now,
    };
    final newTerms =
        newSignIn && row != null && row['terms_accepted_at'] == null;
    final newPrivacy =
        newSignIn && row != null && row['privacy_accepted_at'] == null;
    if (newTerms) update['terms_accepted_at'] = now;
    if (newPrivacy) update['privacy_accepted_at'] = now;
    if (update.isNotEmpty) {
      await client.from('profiles').update(update).eq('id', userId);
    }

    for (final (type, recorded) in [
      ('terms_of_service', newTerms),
      ('privacy_policy', newPrivacy),
    ]) {
      if (!recorded) continue;
      await client.rpc<dynamic>(
        'record_consent',
        params: <String, dynamic>{
          'profile_id': userId,
          'consent_type': type,
          'consent_version': currentLegalVersion,
          'granted': true,
        },
      );
    }
  } catch (_) {
    // Retried on the next sign-in.
  }
  if (language != null) {
    try {
      await saveProfileLanguage(client, language);
    } catch (_) {}
  }
}
