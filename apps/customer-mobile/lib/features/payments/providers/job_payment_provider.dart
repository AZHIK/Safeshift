import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../core/errors/error_handler.dart';
import '../../../core/network/supabase_client.dart';
import '../../ride/data/ride_repository.dart';

enum JobPaymentPhase {
  /// Asking the server whether the job is paid.
  checking,
  unpaid,

  /// The prompt is being requested.
  sending,

  /// The prompt is on the customer's phone.
  waiting,
  paid,
}

class JobPaymentState {
  const JobPaymentState(this.phase, {this.error});

  final JobPaymentPhase phase;

  /// Why the last attempt did not work. Stays until the next attempt.
  final String? error;
}

final paymentRepositoryProvider = Provider<RideRepository>(
  (ref) => RideRepository(ref.watch(supabaseProvider)),
);

/// Mobile-money payment of one job. It is separate from the ride state so it
/// outlives the tracking sheet: a job usually completes, and that sheet
/// closes, before the customer has paid.
final jobPaymentProvider = NotifierProvider.autoDispose
    .family<JobPaymentNotifier, JobPaymentState, String>(
      JobPaymentNotifier.new,
    );

class JobPaymentNotifier extends Notifier<JobPaymentState> {
  JobPaymentNotifier(this.jobId);

  final String jobId;

  static const pollInterval = Duration(seconds: 5);

  Timer? _poll;
  bool _checking = false;

  RideRepository get _repo => ref.read(paymentRepositoryProvider);

  @override
  JobPaymentState build() {
    ref.onDispose(() => _poll?.cancel());
    unawaited(Future<void>.microtask(refresh));
    return const JobPaymentState(JobPaymentPhase.checking);
  }

  Future<void> refresh() async {
    if (_checking || !ref.mounted) return;
    _checking = true;
    try {
      final status = await _repo.paymentStatus(jobId);
      if (!ref.mounted || state.phase == JobPaymentPhase.sending) return;
      _apply(status);
    } catch (_) {
      // While waiting, the next poll retries. On the first check offer to
      // pay: the server never starts a second prompt for a job.
      if (ref.mounted && state.phase == JobPaymentPhase.checking) {
        state = const JobPaymentState(JobPaymentPhase.unpaid);
      }
    } finally {
      _checking = false;
    }
  }

  void _apply(JobPaymentStatus status) {
    if (status.isPaid) {
      _stop();
      state = const JobPaymentState(JobPaymentPhase.paid);
    } else if (status.attempt == 'pending') {
      _wait();
    } else {
      final wasWaiting = state.phase == JobPaymentPhase.waiting;
      _stop();
      state = JobPaymentState(
        JobPaymentPhase.unpaid,
        error: !wasWaiting
            ? state.error
            : status.attempt == 'cancelled'
            ? tr(
                'The payment was cancelled or not approved in time. Try again.',
                'Malipo yameghairiwa au hayakuthibitishwa kwa wakati. Jaribu tena.',
              )
            : tr(
                'The payment did not go through. Check your mobile money balance and try again.',
                'Malipo hayakufanikiwa. Angalia salio lako kisha ujaribu tena.',
              ),
      );
    }
  }

  /// Sends the prompt to [phone] (255XXXXXXXXX).
  Future<void> pay(String phone) async {
    if (!ref.mounted || state.phase != JobPaymentPhase.unpaid) return;
    state = const JobPaymentState(JobPaymentPhase.sending);
    try {
      final result = await _repo.initiatePayment(
        jobId: jobId,
        phone: phone,
        idempotencyKey:
            'customer-payment-$jobId-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}',
      );
      if (!ref.mounted) return;
      if (result.status == 'succeeded') {
        state = const JobPaymentState(JobPaymentPhase.paid);
      } else {
        _wait();
      }
    } catch (error, stack) {
      if (!ref.mounted) return;
      state = JobPaymentState(
        JobPaymentPhase.unpaid,
        error: ErrorHandler.map(error, stackTrace: stack).message,
      );
    }
  }

  void _wait() {
    state = const JobPaymentState(JobPaymentPhase.waiting);
    _poll ??= Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  void _stop() {
    _poll?.cancel();
    _poll = null;
  }
}
