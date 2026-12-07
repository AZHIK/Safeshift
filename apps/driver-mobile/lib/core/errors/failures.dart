import 'package:safeshift_shared/safeshift_shared.dart' show tr;

// Planned: extend with field-level details and error codes when the API
// contract
// is finalized in a later sprint.

/// Base failure type returned by repositories.
abstract class Failure {
  const Failure(this.message);

  final String message;
}

class ServerFailure extends Failure {
  ServerFailure([String? message])
    : super(
        message ??
            tr(
              'Server error. Please try again.',
              'Hitilafu ya seva. Tafadhali jaribu tena.',
            ),
      );
}

class CacheFailure extends Failure {
  CacheFailure([String? message])
    : super(
        message ??
            tr(
              'Cache error. Please try again.',
              'Hitilafu ya hifadhi. Tafadhali jaribu tena.',
            ),
      );
}

class NetworkFailure extends Failure {
  NetworkFailure([String? message])
    : super(message ?? tr('No internet connection.', 'Hakuna mtandao.'));
}

class AuthFailure extends Failure {
  AuthFailure([String? message])
    : super(
        message ?? tr('Authentication failed.', 'Uthibitishaji umeshindikana.'),
      );
}

class ValidationFailure extends Failure {
  ValidationFailure([String? message])
    : super(message ?? tr('Invalid input.', 'Taarifa si sahihi.'));
}
