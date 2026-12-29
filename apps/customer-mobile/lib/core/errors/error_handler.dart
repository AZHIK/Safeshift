import 'dart:async';

import 'package:logger/logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart'
    show mobileMoneyErrorMessage, tr;

import 'failures.dart';

/// Maps backend, auth, and network errors to user-safe [Failure] messages.
///
/// Raw error details are logged locally for diagnostics but never rendered.
abstract final class ErrorHandler {
  static final Logger _logger = Logger(
    printer: PrettyPrinter(methodCount: 0, errorMethodCount: 8),
  );

  static Failure map(Object error, {StackTrace? stackTrace}) {
    _logger.e(
      'SafeShift operation failed',
      error: error,
      stackTrace: stackTrace,
    );

    if (error is Failure) return error;

    if (error is AuthException) {
      final message = error.message.toLowerCase();
      if (message.contains('invalid') || message.contains('token')) {
        return AuthFailure(
          tr(
            'That code is invalid or has expired.',
            'Msimbo huo si sahihi au muda wake umeisha.',
          ),
        );
      }
      if (message.contains('rate') || message.contains('too many')) {
        return AuthFailure(
          tr(
            'Too many attempts. Please wait a moment and try again.',
            'Majaribio ni mengi mno. Tafadhali subiri kidogo kisha ujaribu tena.',
          ),
        );
      }
      if (message.contains('phone')) {
        return AuthFailure(
          tr(
            'We could not send a code to that number. Check it and try again.',
            'Hatukuweza kutuma msimbo kwa namba hiyo. Iangalie kisha ujaribu tena.',
          ),
        );
      }
      return AuthFailure(
        tr(
          'Sign-in failed. Please try again.',
          'Kuingia kumeshindikana. Tafadhali jaribu tena.',
        ),
      );
    }

    if (error is FunctionException) {
      return _mapFunctionError(error);
    }

    if (error is PostgrestException) {
      if (error.code == '42501' || error.code == 'PGRST301') {
        return AuthFailure(
          tr(
            'You do not have permission to do that.',
            'Huna ruhusa ya kufanya hivyo.',
          ),
        );
      }
      if (error.code == 'PGRST116') {
        return ServerFailure(
          tr('That record could not be found.', 'Taarifa hiyo haikupatikana.'),
        );
      }
      final domainMessage = _friendlyDomainMessage(error.message);
      if (domainMessage != null) return ServerFailure(domainMessage);
      return ServerFailure(
        tr(
          'The server could not complete that request.',
          'Seva haikuweza kukamilisha ombi hilo.',
        ),
      );
    }

    if (error is TimeoutException) {
      return NetworkFailure(
        tr(
          'The request timed out. Check your connection and try again.',
          'Ombi limechukua muda mrefu. Angalia muunganisho wako kisha ujaribu tena.',
        ),
      );
    }

    final text = error.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('network') ||
        text.contains('connection') ||
        text.contains('failed host lookup')) {
      return NetworkFailure(
        tr(
          'You appear to be offline. Showing saved data where available.',
          'Inaonekana huna mtandao. Tunaonyesha taarifa zilizohifadhiwa zinapopatikana.',
        ),
      );
    }

    return ServerFailure(
      tr(
        'Something went wrong. Please try again.',
        'Hitilafu imetokea. Tafadhali jaribu tena.',
      ),
    );
  }

  static Failure _mapFunctionError(FunctionException error) {
    final details = error.details;
    if (details is Map) {
      final nested = details['error'];
      if (nested is Map) {
        final message = nested['message'];
        if (message is String && message.trim().isNotEmpty) {
          return ServerFailure(_friendlyServerMessage(message));
        }
      }
      final message = details['message'];
      if (message is String && message.trim().isNotEmpty) {
        return ServerFailure(_friendlyServerMessage(message));
      }
    }
    if (error.status == 401 || error.status == 403) {
      return AuthFailure(
        tr(
          'Your session has expired. Please sign in again.',
          'Muda wako wa kuingia umeisha. Tafadhali ingia tena.',
        ),
      );
    }
    if (error.status == 429) {
      return ServerFailure(
        tr(
          'Too many requests. Please wait and retry.',
          'Maombi ni mengi mno. Tafadhali subiri kisha ujaribu tena.',
        ),
      );
    }
    return ServerFailure(
      tr(
        'The service is unavailable right now.',
        'Huduma haipatikani kwa sasa.',
      ),
    );
  }

  /// Turns known database domain errors into actionable copy.
  ///
  /// The quote engine raises SQLSTATE 22023 for business-rule failures (for
  /// example an out-of-area pickup). Without this mapping PostgREST surfaces
  /// them as the generic "server could not complete that request" message.
  static String? _friendlyDomainMessage(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains(
      'destination point is outside every active service city',
    )) {
      return tr(
        'That destination is outside our service area. Choose a drop-off inside Dar es Salaam and try again.',
        'Unakoenda ni nje ya eneo letu la huduma. Chagua mahali pa kufikisha ndani ya Dar es Salaam kisha ujaribu tena.',
      );
    }
    if (lower.contains('pickup point is outside every active service city') ||
        lower.contains('outside every active service city')) {
      return tr(
        'That pickup is outside our service area. Choose a pickup inside Dar es Salaam and try again.',
        'Mahali pa kuchukua ni nje ya eneo letu la huduma. Chagua mahali ndani ya Dar es Salaam kisha ujaribu tena.',
      );
    }
    // The quote engine already writes actionable copy for these; pass it
    // through instead of replacing it with the generic server error.
    if (lower.contains('choose a larger vehicle') ||
        lower.contains('choose an allowed vehicle') ||
        lower.contains('choose another vehicle') ||
        lower.contains('add an approximate value') ||
        lower.contains('declared value exceeds') ||
        lower.contains('route distance is too long') ||
        lower.contains('scheduled time is in the past') ||
        lower.contains('scheduled at most 60 days ahead') ||
        lower.contains('at most 8 parcel photos') ||
        lower.contains('parcel photos can only be changed') ||
        lower.contains('distance_km must be') ||
        lower.contains('duration_min must be') ||
        lower.contains('cargo_description must be') ||
        lower.contains('scheduled time') ||
        lower.contains('declared_value_tzs must be')) {
      return raw.trim();
    }
    if (lower.contains('no active pricing plan') ||
        lower.contains('no active published version')) {
      return tr(
        'Bookings are not open for that vehicle right now. Try another vehicle or check back shortly.',
        'Maagizo hayajafunguliwa kwa gari hilo kwa sasa. Jaribu gari lingine au angalia tena baadaye.',
      );
    }
    if (lower.contains('vehicle type') &&
        (lower.contains('not available') || lower.contains('not found'))) {
      return tr(
        'That vehicle is not available at this pickup. Try another vehicle.',
        'Gari hilo halipatikani mahali hapa pa kuchukua. Jaribu gari lingine.',
      );
    }
    if (lower.contains('cargo type') && lower.contains('not available')) {
      return tr(
        'That cargo type is not available at this pickup. Try another option.',
        'Aina hiyo ya mzigo haipatikani mahali hapa pa kuchukua. Jaribu chaguo lingine.',
      );
    }
    if (lower.contains('quote') && lower.contains('has expired')) {
      return tr(
        'That quote expired. Please request a fresh quote.',
        'Bei hiyo imeisha muda. Tafadhali omba bei mpya.',
      );
    }
    if (lower.contains('quote') && lower.contains('has already been used')) {
      return tr(
        'That quote was already used. Please request a fresh quote.',
        'Bei hiyo imeshatumika. Tafadhali omba bei mpya.',
      );
    }
    if (lower.contains('promo code') && lower.contains('does not exist')) {
      return tr(
        'That promo code does not exist.',
        'Msimbo huo wa punguzo haupo.',
      );
    }
    if (lower.contains('promo code') && lower.contains('not valid')) {
      final reason = RegExp(
        r'not valid:\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(raw.trim())?.group(1)?.trim();
      return reason == null || reason.isEmpty
          ? tr(
              'That promo code is not valid for this quote.',
              'Msimbo huo wa punguzo hautumiki kwa bei hii.',
            )
          : tr(
              'Promo not applied: ${reason.replaceAll(RegExp(r'[.\s]+$'), '')}.',
              'Punguzo halijatumika: ${reason.replaceAll(RegExp(r'[.\s]+$'), '')}.',
            );
    }
    return null;
  }

  static String _friendlyServerMessage(String raw) {
    final moneyMessage = mobileMoneyErrorMessage(raw);
    if (moneyMessage != null) return moneyMessage;

    final domainMessage = _friendlyDomainMessage(raw);
    if (domainMessage != null) return domainMessage;

    final lower = raw.toLowerCase();
    if (lower.contains('invalid otp') || lower.contains('otp')) {
      return tr(
        'That delivery code is invalid or has expired.',
        'Msimbo huo wa kufikisha si sahihi au muda wake umeisha.',
      );
    }
    if (lower.contains('expired')) {
      return tr(
        'That request has expired. Please try again.',
        'Ombi hilo limeisha muda. Tafadhali jaribu tena.',
      );
    }
    if (lower.contains('not found')) {
      return tr(
        'We could not find that record.',
        'Hatukuweza kupata taarifa hiyo.',
      );
    }
    if (lower.contains('not authorised') ||
        lower.contains('not authorized') ||
        lower.contains('permission')) {
      return tr(
        'You do not have permission to do that.',
        'Huna ruhusa ya kufanya hivyo.',
      );
    }
    return tr(
      'The server could not complete that request.',
      'Seva haikuweza kukamilisha ombi hilo.',
    );
  }
}
