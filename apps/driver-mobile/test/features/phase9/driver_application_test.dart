import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_driver/features/phase9/domain/driver_application.dart';

void main() {
  bool complete(
    Set<String> codes, {
    String? status = 'pending',
    bool inFleet = false,
  }) => isApplicationComplete(
    verificationStatus: status,
    inFleet: inFleet,
    documentCodes: codes,
  );

  test('a driver with no documents stays in the application', () {
    expect(complete({}), isFalse);
    expect(complete({}, status: null), isFalse);
  });

  test('every single document is needed', () {
    for (final code in applicationDocumentCodes) {
      expect(
        complete(applicationDocumentCodes.toSet()..remove(code)),
        isFalse,
        reason: code,
      );
    }
    expect(complete(applicationDocumentCodes.toSet()), isTrue);
  });

  test('decided and fleet drivers are not sent back', () {
    expect(complete({}, status: 'verified'), isTrue);
    expect(complete({}, status: 'rejected'), isTrue);
    expect(complete({}, inFleet: true), isTrue);
  });

  test('details can be edited until staff approve the driver', () {
    bool canEdit(String? status, {bool inFleet = false}) =>
        canEditApplication(verificationStatus: status, inFleet: inFleet);
    expect(canEdit('pending'), isTrue);
    expect(canEdit('rejected'), isTrue);
    expect(canEdit('verified'), isFalse);
    expect(canEdit('suspended'), isFalse);
    expect(canEdit('re_verification_due'), isFalse);
    expect(canEdit('pending', inFleet: true), isFalse);
  });
}
