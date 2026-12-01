// The documents a driver and their vehicle must give to be verified.
//
// The list is SafeShift's document catalogue for the driver's country
// (public.document_requirements, migration 0192) — the same list the fleet
// console asks of a fleet owner's drivers and vehicles, so every driver is
// held to one standard however they join.

/// A catalogue document type.
class DocumentRequirement {
  const DocumentRequirement({
    required this.id,
    required this.code,
    required this.name,
    required this.isRequired,
    required this.hasExpiry,
    this.description,
  });

  factory DocumentRequirement.fromJson(Map<String, dynamic> json) =>
      DocumentRequirement(
        id: json['id'].toString(),
        code: (json['code'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        description: json['description'] as String?,
        isRequired: json['is_required'] == true,
        hasExpiry: json['has_expiry'] == true,
      );

  final String id;
  final String code;
  final String name;
  final String? description;
  final bool isRequired;
  final bool hasExpiry;

  /// The insurance certificate also records the insurance company.
  bool get needsIssuer => code == 'insurance_certificate';

  String get issuerLabel => 'Insurance provider';
}

/// What the driver has entered for one document.
class DocumentDraft {
  bool hasFile = false;
  String number = '';
  DateTime? expiresAt;
  String issuer = '';
}

/// Problems with the drafts, in catalogue order; empty when they can be sent.
/// A required document must be complete. An optional one is sent only when a
/// file was chosen, and then it must be complete too.
List<String> validateDocumentDrafts(
  List<DocumentRequirement> requirements,
  Map<String, DocumentDraft> drafts,
  DateTime today,
) {
  final problems = <String>[];
  final day = DateTime(today.year, today.month, today.day);
  for (final requirement in requirements) {
    final draft = drafts[requirement.id] ?? DocumentDraft();
    if (!draft.hasFile) {
      if (requirement.isRequired) {
        problems.add('${requirement.name}: upload a photo of it.');
      }
      continue;
    }
    if (draft.number.trim().isEmpty) {
      problems.add('${requirement.name}: enter the document number.');
    }
    if (requirement.hasExpiry && draft.expiresAt == null) {
      problems.add('${requirement.name}: choose the expiry date.');
    }
    final expires = draft.expiresAt;
    if (expires != null &&
        DateTime(expires.year, expires.month, expires.day).isBefore(day)) {
      problems.add('${requirement.name}: this document has expired.');
    }
    if (requirement.needsIssuer && draft.issuer.trim().isEmpty) {
      problems.add('${requirement.name}: enter the insurance provider.');
    }
  }
  return problems;
}
