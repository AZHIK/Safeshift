import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../home/data/driver_repository.dart';
import '../../../phase9/domain/document_requirements.dart';
import '../../../phase9/presentation/verification_photos.dart';
import '../../providers/documents_provider.dart';

/// Gives a newer version of a document: its photo, number and expiry date.
/// Closes with `true` once it was sent.
class ReplaceDocumentSheet extends ConsumerStatefulWidget {
  const ReplaceDocumentSheet({super.key, required this.document});

  final DriverDocumentSnapshot document;

  @override
  ConsumerState<ReplaceDocumentSheet> createState() =>
      _ReplaceDocumentSheetState();
}

class _ReplaceDocumentSheetState extends ConsumerState<ReplaceDocumentSheet> {
  late final _number = TextEditingController(
    text: widget.document.documentNumber,
  );
  late final _issuer = TextEditingController(text: widget.document.issuer);
  PickedPhoto? _photo;
  DateTime? _expiresAt;
  bool _saving = false;
  List<String> _problems = const [];

  DocumentRequirement get _requirement => DocumentRequirement(
    id: widget.document.id,
    code: widget.document.code,
    name: widget.document.title,
    isRequired: true,
    hasExpiry: widget.document.expiryRequired,
  );

  @override
  void dispose() {
    _number.dispose();
    _issuer.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final photo = await pickDocumentPhoto(context);
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _pickExpiry() async {
    FocusScope.of(context).unfocus();
    final today = DateUtils.dateOnly(DateTime.now());
    final value = await showDatePicker(
      context: context,
      initialDate: _expiresAt ?? today.add(const Duration(days: 365)),
      firstDate: today,
      lastDate: DateTime(2100),
      helpText: tr('Expiry date', 'Tarehe ya kuisha'),
    );
    if (value != null && mounted) setState(() => _expiresAt = value);
  }

  Future<void> _send() async {
    final requirement = _requirement;
    final draft = DocumentDraft()
      ..hasFile = _photo != null
      ..number = _number.text
      ..issuer = _issuer.text
      ..expiresAt = _expiresAt;
    final problems = validateDocumentDrafts(
      [requirement],
      {requirement.id: draft},
      DateTime.now(),
    );
    setState(() => _problems = problems);
    if (problems.isNotEmpty) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(documentsStateProvider.notifier)
          .replace(
            widget.document,
            bytes: _photo!.bytes,
            extension: _photo!.extension,
            mimeType: _photo!.mimeType,
            documentNumber: draft.number.trim(),
            expiresAt: draft.expiresAt,
            issuer: requirement.needsIssuer ? draft.issuer.trim() : null,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _problems = [
          // The function's own checks are written for the driver to read.
          error is PostgrestException && error.code == '22023'
              ? error.message
              : ErrorHandler.map(error, stackTrace: stack).message,
        ];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document;
    final colors = context.colors;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSizes.lg,
            0,
            AppSizes.lg,
            MediaQuery.viewInsetsOf(context).bottom + AppSizes.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [doc.title, ?doc.subjectLabel].join(' · '),
                style: TextStyles.headline,
              ),
              const SizedBox(height: AppSizes.xs),
              Text(
                tr(
                  'Enter the details from the new document. SafeShift staff will check it.',
                  'Weka taarifa za hati mpya. Wafanyakazi wa SafeShift wataikagua.',
                ),
                style: TextStyles.body.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: AppSizes.md),
              if (_photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSizes.borderRadius),
                  child: Image.memory(
                    _photo!.bytes,
                    height: 160,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: AppSizes.sm),
              ],
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickPhoto,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(
                  _photo == null
                      ? tr('Add a photo', 'Ongeza picha')
                      : tr('Change photo', 'Badilisha picha'),
                ),
              ),
              const SizedBox(height: AppSizes.sm),
              TextField(
                controller: _number,
                enabled: !_saving,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: tr('Document number', 'Namba ya hati'),
                ),
              ),
              if (_requirement.needsIssuer) ...[
                const SizedBox(height: AppSizes.sm),
                TextField(
                  controller: _issuer,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: _requirement.issuerLabel,
                  ),
                ),
              ],
              const SizedBox(height: AppSizes.sm),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickExpiry,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _expiresAt != null
                      ? DateFormat('d MMM yyyy').format(_expiresAt!)
                      : doc.expiryRequired
                      ? tr('New expiry date', 'Tarehe mpya ya kuisha')
                      : tr(
                          'Expiry date (optional)',
                          'Tarehe ya kuisha (si lazima)',
                        ),
                ),
              ),
              for (final problem in _problems) ...[
                const SizedBox(height: AppSizes.xs),
                Text(
                  problem,
                  style: TextStyles.caption.copyWith(color: colors.error),
                ),
              ],
              const SizedBox(height: AppSizes.md),
              FilledButton(
                onPressed: _saving ? null : _send,
                child: Text(
                  _saving
                      ? tr('Sending…', 'Inatuma…')
                      : tr('Send for review', 'Tuma kwa ukaguzi'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
