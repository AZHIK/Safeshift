import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_driver/features/documents/presentation/widgets/replace_document_sheet.dart';
import 'package:safeshift_driver/features/home/data/driver_repository.dart';

void main() {
  const json = {
    'document_id': 'd1',
    'kind': 'vehicle',
    'subject_id': 'v1',
    'subject_label': 'T 123 ABC',
    'code': 'insurance_certificate',
    'title': 'Insurance certificate',
    'status': 'pending',
    'document_number': 'POL-1',
    'issuer': 'Jubilee',
    'expires_at': '2026-01-01T00:00:00.000',
    'expiry_required': true,
    'rejection_reason': null,
  };

  test('a document survives the offline cache', () {
    expect(DriverDocumentSnapshot.fromJson(json).toJson(), json);
  });

  testWidgets('asks for a photo and a new expiry date before sending', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ReplaceDocumentSheet(
              document: DriverDocumentSnapshot.fromJson(json),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Insurance certificate · T 123 ABC'), findsOneWidget);
    expect(find.text('POL-1'), findsOneWidget);
    expect(find.text('Jubilee'), findsOneWidget);

    await tester.tap(find.text('Send for review'));
    await tester.pump();
    expect(find.textContaining('upload a photo'), findsOneWidget);
    // Not prefilled with the old date.
    expect(find.text('New expiry date'), findsOneWidget);
  });
}
