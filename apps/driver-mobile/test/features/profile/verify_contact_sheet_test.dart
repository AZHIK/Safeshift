import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_driver/core/errors/failures.dart';
import 'package:safeshift_driver/core/widgets/inputs/otp_boxes.dart';
import 'package:safeshift_driver/features/profile/data/contact_verifier.dart';
import 'package:safeshift_driver/features/profile/presentation/widgets/verify_contact_sheet.dart';

class _FakeVerifier implements ContactVerifier {
  _FakeVerifier({this.sendError});
  final Failure? sendError;
  final sent = <String>[];
  final codes = <String>[];
  bool linkOpened = false;

  @override
  Future<void> send(ContactKind kind, String value) async {
    if (sendError != null) throw sendError!;
    sent.add(value);
  }

  @override
  Future<void> confirm(ContactKind kind, String value, String code) async {
    codes.add(code);
    if (code != '123456') throw AuthFailure('Wrong code');
  }

  @override
  Future<bool> emailLinkOpened(String email) async => linkOpened;
}

void main() {
  bool? result;

  Future<void> open(
    WidgetTester tester,
    _FakeVerifier verifier,
    ContactKind kind,
    String value,
  ) async {
    result = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactVerifierProvider.overrideWithValue(verifier)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => VerifyContactSheet(kind: kind, value: value),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String code) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(OtpBoxes),
        matching: find.byType(EditableText),
      ),
      code,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a phone is verified only with the right code', (tester) async {
    final verifier = _FakeVerifier();
    await open(tester, verifier, ContactKind.phone, '+255712345678');
    expect(find.byType(OtpBoxes), findsNothing);

    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(verifier.sent, ['+255712345678']);
    expect(find.text('I opened the link'), findsNothing);

    await enter(tester, '000000');
    expect(find.text('Wrong code'), findsOneWidget);
    expect(result, isNull);

    await enter(tester, '123456');
    await tester.pumpAndSettle();
    expect(verifier.codes, ['000000', '123456']);
    expect(result, isTrue);
  });

  testWidgets('an email can also be verified through its link', (tester) async {
    final verifier = _FakeVerifier();
    await open(tester, verifier, ContactKind.email, 'a@example.com');
    await tester.tap(find.text('Send code'));
    await tester.pump();

    await tester.tap(find.text('I opened the link'));
    await tester.pump();
    expect(find.textContaining('not been opened yet'), findsOneWidget);

    verifier.linkOpened = true;
    await tester.tap(find.text('I opened the link'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('when no code can be sent the driver just carries on', (
    tester,
  ) async {
    await open(
      tester,
      _FakeVerifier(sendError: AuthFailure('Not available yet')),
      ContactKind.phone,
      '+255712345678',
    );
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Not available yet'), findsOneWidget);
    expect(find.byType(OtpBoxes), findsNothing);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
