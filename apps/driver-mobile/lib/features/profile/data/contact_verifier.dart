import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/env_config.dart';
import '../../../core/errors/failures.dart';
import '../../../core/network/supabase_client.dart';

enum ContactKind { phone, email }

final contactVerifierProvider = Provider<ContactVerifier>(
  (ref) => ContactVerifier(ref.watch(supabaseProvider).auth),
);

/// Proves that a phone number or email the driver typed is theirs.
///
/// It is added to their sign-in account, which sends a code; the server marks
/// the profile once it is confirmed (migrations 0202 and 0216).
class ContactVerifier {
  ContactVerifier(this._auth);

  final GoTrueClient _auth;

  /// Sends a code to [value].
  Future<void> send(ContactKind kind, String value) async {
    if (kind == ContactKind.phone && await _phoneConfirmsItself()) {
      throw AuthFailure(
        tr(
          'Phone verification is not available yet. You can keep using the app.',
          'Uthibitisho wa simu haupatikani bado. Unaweza kuendelea kutumia programu.',
        ),
      );
    }
    try {
      switch (kind) {
        case ContactKind.phone:
          await _auth.updateUser(UserAttributes(phone: value));
        case ContactKind.email:
          await _auth.updateUser(
            UserAttributes(email: value),
            emailRedirectTo: 'safeshift://login-callback',
          );
      }
    } on AuthException catch (error) {
      throw _failure(error);
    }
  }

  /// Checks the code the driver received.
  Future<void> confirm(ContactKind kind, String value, String code) async {
    try {
      await _auth.verifyOTP(
        phone: kind == ContactKind.phone ? value : null,
        email: kind == ContactKind.email ? value : null,
        token: code,
        type: kind == ContactKind.phone
            ? OtpType.phoneChange
            : OtpType.emailChange,
      );
    } on AuthException catch (error) {
      throw _failure(error);
    }
  }

  /// Whether the link in the email was opened.
  Future<bool> emailLinkOpened(String email) async {
    try {
      final user = (await _auth.refreshSession()).user;
      return user?.email?.toLowerCase() == email.toLowerCase() &&
          user?.emailConfirmedAt != null;
    } on AuthException catch (error) {
      throw _failure(error);
    }
  }

  /// With "Confirm phone" off in the project's sign-in settings, the server
  /// accepts any number without sending a code. That proves nothing, so it
  /// must not count as verified.
  Future<bool> _phoneConfirmsItself() async {
    final env = EnvConfig.current;
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    try {
      final response = await dio.get<Map<String, dynamic>>(
        '${env.supabaseUrl}/auth/v1/settings',
        options: Options(headers: {'apikey': env.supabaseAnonKey}),
      );
      return response.data?['phone_autoconfirm'] != false;
    } on DioException {
      throw NetworkFailure(
        tr(
          'No connection. Check your internet and try again.',
          'Hakuna muunganisho. Angalia intaneti yako kisha ujaribu tena.',
        ),
      );
    } finally {
      dio.close();
    }
  }

  static AuthFailure _failure(AuthException error) =>
      AuthFailure(switch (error.code) {
        'phone_exists' || 'email_exists' || 'user_already_exists' => tr(
          'This belongs to another SafeShift account.',
          'Hii ni ya akaunti nyingine ya SafeShift.',
        ),
        'otp_expired' || 'validation_failed' => tr(
          'That code is invalid or has expired.',
          'Msimbo huo si sahihi au muda wake umeisha.',
        ),
        'over_sms_send_rate_limit' ||
        'over_email_send_rate_limit' ||
        'over_request_rate_limit' => tr(
          'Too many attempts. Please wait a moment and try again.',
          'Majaribio ni mengi mno. Tafadhali subiri kidogo kisha ujaribu tena.',
        ),
        _ => tr(
          'We could not verify this right now. Try again later. You can keep using the app.',
          'Hatukuweza kuthibitisha kwa sasa. Jaribu tena baadaye. Unaweza kuendelea kutumia programu.',
        ),
      });
}
