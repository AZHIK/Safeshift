import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_driver/features/phase9/domain/document_requirements.dart';

void main() {
  const licence = DocumentRequirement(
    id: 'l',
    code: 'driving_licence',
    name: 'Driving licence',
    isRequired: true,
    hasExpiry: true,
  );
  const insurance = DocumentRequirement(
    id: 'i',
    code: 'insurance_certificate',
    name: 'Insurance certificate',
    isRequired: true,
    hasExpiry: true,
  );
  const police = DocumentRequirement(
    id: 'p',
    code: 'police_clearance',
    name: 'Police clearance',
    isRequired: false,
    hasExpiry: true,
  );
  final today = DateTime(2026, 11, 30);

  test('every required document must be uploaded', () {
    expect(validateDocumentDrafts([licence, insurance], {}, today), [
      'Driving licence: upload a photo of it.',
      'Insurance certificate: upload a photo of it.',
    ]);
  });

  test('an uploaded document needs its number, expiry and insurer', () {
    final draft = DocumentDraft()..hasFile = true;
    expect(validateDocumentDrafts([insurance], {'i': draft}, today), [
      'Insurance certificate: enter the document number.',
      'Insurance certificate: choose the expiry date.',
      'Insurance certificate: enter the insurance provider.',
    ]);
  });

  test('an expired document is refused', () {
    final draft = DocumentDraft()
      ..hasFile = true
      ..number = 'DL-1'
      ..expiresAt = DateTime(2026, 11, 29);
    expect(validateDocumentDrafts([licence], {'l': draft}, today), [
      'Driving licence: this document has expired.',
    ]);
  });

  test('complete documents pass and an empty optional one is skipped', () {
    final draft = DocumentDraft()
      ..hasFile = true
      ..number = 'DL-1'
      ..expiresAt = DateTime(2026, 11, 30);
    expect(validateDocumentDrafts([licence, police], {'l': draft}, today), []);
  });

  test('reads the catalogue row', () {
    final requirement = DocumentRequirement.fromJson({
      'id': 'x',
      'code': 'insurance_certificate',
      'name': 'Insurance certificate',
      'is_required': true,
      'has_expiry': true,
    });
    expect(requirement.needsIssuer, isTrue);
    expect(requirement.isRequired, isTrue);
  });
}
