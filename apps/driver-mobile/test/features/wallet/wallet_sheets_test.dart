import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_driver/core/network/supabase_client.dart';
import 'package:safeshift_driver/features/wallet/wallet_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Call = ({String name, String? key, Map<dynamic, dynamic> body});

class _FakeFunctions implements FunctionsClient {
  _FakeFunctions(this.replies);

  final Map<String, (int, Object)> replies;
  final List<_Call> calls = [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #invoke) {
      return super.noSuchMethod(invocation);
    }
    final name = invocation.positionalArguments.first as String;
    final headers = invocation.namedArguments[#headers] as Map?;
    calls.add((
      name: name,
      key: headers?['X-Idempotency-Key'] as String?,
      body: invocation.namedArguments[#body] as Map,
    ));
    final (status, body) = replies[name]!;
    if (status >= 400) {
      return Future<FunctionResponse>.error(
        FunctionException(status: status, details: body),
      );
    }
    return Future.value(FunctionResponse(data: body, status: status));
  }
}

class _FakeAuth implements GoTrueClient {
  @override
  User? get currentUser => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeClient implements SupabaseClient {
  _FakeClient(this.functions);

  @override
  final FunctionsClient functions;

  @override
  final GoTrueClient auth = _FakeAuth();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFunctions functions;
  late Map<String, (int, Object)> replies;

  Future<void> open(WidgetTester tester, Widget sheet) async {
    functions = _FakeFunctions(replies);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [supabaseProvider.overrideWithValue(_FakeClient(functions))],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => sheet,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String amount, String label) async {
    await tester.enterText(find.byType(TextField).first, amount);
    await tester.enterText(find.byType(TextField).last, '0712345678');
    await tester.tap(find.text(label).last);
    await tester.pump();
  }

  testWidgets('a refused deposit is explained in the sheet; retry is new', (
    tester,
  ) async {
    replies = {
      'wallet-topup-initiate': (
        404,
        {
          'data': null,
          'error': {'message': 'no active payment provider in this country'},
        },
      ),
    };
    await open(tester, const TopUpSheet(currency: 'TZS'));
    await submit(tester, '10000', 'Deposit');
    expect(find.textContaining('not switched on yet'), findsOneWidget);
    expect(find.byType(TopUpSheet), findsOneWidget);

    await submit(tester, '10000', 'Deposit');
    expect(functions.calls, hasLength(2));
    expect(functions.calls[0].key, isNot(functions.calls[1].key));
    expect(functions.calls[0].body['phone'], '255712345678');
  });

  testWidgets('a deposit closes the sheet once it is confirmed', (
    tester,
  ) async {
    replies = {
      'wallet-topup-initiate': (
        201,
        {
          'data': {'topup_id': 't1', 'status': 'pending'},
        },
      ),
      'wallet-topup-status': (
        200,
        {
          'data': {'topup_id': 't1', 'status': 'succeeded'},
        },
      ),
    };
    await open(tester, const TopUpSheet(currency: 'TZS'));
    await submit(tester, '10000', 'Deposit');
    expect(find.textContaining('Approve the payment'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wallet topped up.'), findsOneWidget);
    expect(find.byType(TopUpSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('withdrawals below the provider minimum are stopped', (
    tester,
  ) async {
    replies = {};
    await open(tester, const WithdrawSheet(currency: 'TZS', available: 20000));
    await submit(tester, '4000', 'Withdraw');
    expect(find.text('Enter at least 5,000.'), findsOneWidget);
    expect(functions.calls, isEmpty);
  });

  testWidgets('a returned withdrawal is explained in the sheet', (
    tester,
  ) async {
    replies = {
      'wallet-withdraw-initiate': (
        200,
        {
          'data': {'withdrawal_id': 'w1', 'status': 'failed'},
        },
      ),
    };
    await open(tester, const WithdrawSheet(currency: 'TZS', available: 20000));
    await submit(tester, '10000', 'Withdraw');
    expect(find.textContaining('back in your wallet'), findsOneWidget);
  });
}
