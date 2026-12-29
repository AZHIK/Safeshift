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
      final offerMessage = _offerMessage(error.message);
      if (offerMessage != null) return ServerFailure(offerMessage);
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

  /// Plain-language outcomes for accepting a job offer, which the server
  /// raises as check violations with stable messages.
  static String? _offerMessage(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('already been taken by another driver') ||
        lower.contains('auto_reassigned')) {
      return tr(
        'Another driver accepted this job first.',
        'Dereva mwingine amekubali kazi hii kwanza.',
      );
    }
    if (lower.contains('customer cancelled this job')) {
      return tr(
        'The customer cancelled this job.',
        'Mteja ameghairi kazi hii.',
      );
    }
    if (lower.contains('offer has expired') ||
        lower.contains('offer is no longer available') ||
        lower.contains('job is no longer available')) {
      return tr(
        'This offer is no longer available.',
        'Ofa hii haipatikani tena.',
      );
    }
    if (lower.contains('already have an active job')) {
      return tr(
        'Finish your current job before accepting another.',
        'Maliza kazi yako ya sasa kabla ya kukubali nyingine.',
      );
    }
    if (lower.contains('does not match the quoted vehicle type')) {
      return tr(
        'Your current vehicle does not match the vehicle this job needs.',
        'Gari lako la sasa halilingani na gari linalohitajika kwa kazi hii.',
      );
    }
    if (lower.contains('deadlock')) {
      return tr(
        'Another driver accepted this job first.',
        'Dereva mwingine amekubali kazi hii kwanza.',
      );
    }
    if (lower.contains('can no longer be released')) {
      return tr(
        'The cargo is already verified, so this job cannot be handed back. Contact support.',
        'Mzigo umeshathibitishwa, kwa hiyo kazi hii haiwezi kurudishwa. Wasiliana na msaada.',
      );
    }
    if (lower.contains('before reporting a no-show')) {
      return tr(
        'Wait the full free waiting time before reporting a no-show.',
        'Subiri muda wote wa kusubiri bure kabla ya kuripoti kutofika kwa mteja.',
      );
    }
    if (lower.contains('mark yourself as arrived')) {
      return tr(
        'Mark yourself as arrived at the pickup first.',
        'Jiweke kuwa umefika mahali pa kuchukua kwanza.',
      );
    }
    if (lower.contains('cargo can only be refused')) {
      return tr(
        'Cargo can only be refused at the pickup, before loading.',
        'Mzigo unaweza kukataliwa mahali pa kuchukua tu, kabla ya kupakia.',
      );
    }
    if (lower.contains('only the assigned driver')) {
      return tr(
        'This job is no longer assigned to you.',
        'Kazi hii si yako tena.',
      );
    }
    return null;
  }

  static String _friendlyServerMessage(String raw) {
    final moneyMessage = mobileMoneyErrorMessage(raw);
    if (moneyMessage != null) return moneyMessage;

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
