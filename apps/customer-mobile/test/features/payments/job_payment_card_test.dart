import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_customer/features/auth/providers/auth_provider.dart';
import 'package:safeshift_customer/features/auth/domain/entities/auth_state.dart';
import 'package:safeshift_customer/features/payments/presentation/job_payment_card.dart';
import 'package:safeshift_customer/features/payments/providers/job_payment_provider.dart';
import 'package:safeshift_customer/features/ride/data/ride_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

class _FakeRepo implements RideRepository {
  JobPaymentStatus status = const JobPaymentStatus(payment: 'pending');
  Object? payError;
  final List<String> phones = [];

  @override
  Future<JobPaymentStatus> paymentStatus(String jobId) async => status;

  @override
  Future<PaymentInitiation> initiatePayment({
    required String jobId,
    required String phone,
    required String idempotencyKey,
  }) async {
    phones.add(phone);
    final error = payError;
    if (error != null) throw error;
    status = const JobPaymentStatus(payment: 'pending', attempt: 'pending');
    return const PaymentInitiation(
      paymentId: 'p',
      providerCode: 'snippe',
      orderReference: 'PY1',
      status: 'pending',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

void main() {
  late _FakeRepo repo;
  late ValueNotifier<String> screen;

  Future<void> open(WidgetTester tester) async {
    repo = _FakeRepo();
    screen = ValueNotifier('tracking');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          paymentRepositoryProvider.overrideWithValue(repo),
          authProvider.overrideWith(_FakeAuth.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: screen,
              builder: (_, name, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: JobPaymentCard(
                  key: ValueKey(name),
                  jobId: 'job-1',
                  isCash: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> enterPhone(WidgetTester tester) async {
    await tester.tap(find.text('Pay with mobile money'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0712345678');
  }

  Future<void> send(WidgetTester tester) async {
    await tester.tap(find.text('Send prompt'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('waits for approval, then shows the payment as received', (
    tester,
  ) async {
    await open(tester);
    await enterPhone(tester);
    await send(tester);
    expect(repo.phones, ['255712345678']);
    expect(find.textContaining('Enter your PIN'), findsOneWidget);

    repo.status = const JobPaymentStatus(payment: 'paid');
    await tester.pump(JobPaymentNotifier.pollInterval);
    await tester.pump();
    expect(find.textContaining('Payment received'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled prompt says so and can be retried', (tester) async {
    await open(tester);
    await enterPhone(tester);
    await send(tester);
    repo.status = const JobPaymentStatus(
      payment: 'pending',
      attempt: 'cancelled',
    );
    await tester.pump(JobPaymentNotifier.pollInterval);
    await tester.pump();
    expect(find.textContaining('was cancelled'), findsOneWidget);
    expect(find.text('Pay with mobile money'), findsOneWidget);
  });

  testWidgets('shows why the server refused', (tester) async {
    await open(tester);
    repo.payError = const FunctionException(
      status: 404,
      details: {
        'error': {'message': 'no active payment provider in this country'},
      },
    );
    await enterPhone(tester);
    await send(tester);
    expect(find.textContaining('not switched on yet'), findsOneWidget);
  });

  testWidgets('the payment goes ahead if the job completes mid-dialog', (
    tester,
  ) async {
    await open(tester);
    await enterPhone(tester);
    screen.value = 'done';
    await tester.pumpAndSettle();
    await send(tester);
    expect(repo.phones, ['255712345678']);
    expect(find.textContaining('Enter your PIN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
