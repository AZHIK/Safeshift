// The driver's application to be verified, as a short guided flow:
// about you → identity → vehicle → insurance → review.
//
// Each step checks its own fields before moving on and shows what is missing
// beside the field. Submitting remembers what it has already saved, so a
// retry after a dropped connection carries on instead of starting over.
//
// Until staff approve the driver, the same form reopens with what they sent
// (`editing`): it starts at the review, and every step returns there.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/env_config.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/network/supabase_client.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/feedback/app_snackbar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../vehicle/presentation/widgets/make_model_fields.dart';
import '../../documents/providers/documents_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../../vehicle/providers/vehicle_provider.dart';
import '../domain/driver_application.dart';
import '../providers/driver_application_provider.dart';
import 'verification_photos.dart';

final _iconBaseUrl = EnvConfig.current.supabaseUrl;
final _dateFormat = DateFormat('d MMM yyyy');

List<String> get _stepTitles => [
  tr('About you', 'Kukuhusu'),
  tr('Identity', 'Utambulisho'),
  tr('Vehicle', 'Gari'),
  tr('Insurance', 'Bima'),
  tr('Review', 'Hakiki'),
];
const _photoStep = 0;
const _identityStep = 1;
const _vehicleStep = 2;
const _insuranceStep = 3;
const _reviewStep = 4;

/// A message a driver can act on, from whatever the backend threw.
String _friendlyError(Object error) {
  if (error is PostgrestException) return error.message;
  if (error is StorageException) {
    return tr(
      'A photo could not be uploaded (${error.message}). Try again.',
      'Picha haikuweza kupakiwa (${error.message}). Jaribu tena.',
    );
  }
  if (error is AuthException) return error.message;
  final text = error.toString();
  if (text.contains('SocketException') || text.contains('ClientException')) {
    return tr(
      'No connection. Check your internet and try again.',
      'Hakuna muunganisho. Angalia intaneti yako kisha ujaribu tena.',
    );
  }
  return text.replaceFirst(RegExp(r'^(Bad state|Exception): '), '');
}

class DriverOnboardingScreen extends ConsumerStatefulWidget {
  const DriverOnboardingScreen({super.key, this.editing = false});

  /// Changing an application that was already sent.
  final bool editing;

  @override
  ConsumerState<DriverOnboardingScreen> createState() =>
      _DriverOnboardingScreenState();
}

class _DriverOnboardingScreenState
    extends ConsumerState<DriverOnboardingScreen> {
  final _scroll = ScrollController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _nationalId = TextEditingController();
  final _licenceNumber = TextEditingController();
  final _registration = TextEditingController();
  final _capacity = TextEditingController(text: '1000');
  final _year = TextEditingController();
  final _color = TextEditingController();
  final _insuranceProvider = TextEditingController();
  final _insurancePolicy = TextEditingController();

  // The contact the driver signed in with is taken from their account; they
  // only enter the other one.
  String? _signInPhone;
  String? _signInEmail;

  PickedPhoto? _profilePhoto;
  final List<PickedPhoto> _vehiclePhotos = [];
  final Map<String, PickedPhoto?> _documents = {
    for (final code in applicationDocumentCodes) code: null,
  };
  DateTime? _licenceExpiry;
  DateTime? _insuranceExpiry;
  String? _countryId;
  String? _cityId;
  String? _vehicleTypeId;
  String? _makeId;
  String? _modelId;
  List<VehicleTypeOption> _vehicleTypes = const [];
  List<Map<String, dynamic>> _countries = const [];
  bool _confirmed = false;

  int _step = 0;
  int _furthestStep = 0;
  final Set<int> _attempted = {};

  bool _loading = true;
  String? _loadError;
  bool _saving = false;
  String? _savingLabel;
  double? _savingProgress;

  // What a failed submit already saved, so a retry carries on from there.
  bool _savedProfile = false;
  String? _savedVehicleId;
  bool _savedVehiclePhotos = false;
  final Set<String> _savedDocuments = {};

  // What is already on the server, from this or an earlier visit.
  final Map<String, String> _documentIds = {};
  final Map<String, Map<String, dynamic>> _documentDetails = {};
  String? _photoUrl;
  String _loadedAnswers = '';
  List<Map<String, dynamic>> _documentTypes = const [];
  bool _driverExists = false;
  bool _photoOnFile = false;
  bool _vehicleLocked = false;
  List<String> _vehiclePhotosOnFile = const [];
  bool _savedDriverRequest = false;
  bool _savedVehicleRequest = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final controller in [
      _firstName,
      _lastName,
      _phone,
      _email,
      _nationalId,
      _licenceNumber,
      _registration,
      _capacity,
      _year,
      _color,
      _insuranceProvider,
      _insurancePolicy,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Loading
  // -------------------------------------------------------------------------

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final client = ref.read(supabaseProvider);
      final uid = client.auth.currentUser?.id;
      final profile = uid == null
          ? null
          : await client
                .from('profiles')
                .select(
                  'default_country_id, avatar_url, full_name, phone, email',
                )
                .eq('id', uid)
                .maybeSingle();
      final name = _nameParts(profile?['full_name'] as String?);
      _firstName.text = name.first;
      _lastName.text = name.skip(1).join(' ');
      final account = client.auth.currentUser;
      final signInPhone = account?.phone?.trim() ?? '';
      final signInEmail = account?.email?.trim() ?? '';
      _signInPhone = signInPhone.isEmpty
          ? null
          : '+${signInPhone.replaceFirst('+', '')}';
      _signInEmail = signInEmail.isEmpty ? null : signInEmail;
      _phone.text = _signInPhone ?? profile?['phone'] as String? ?? '';
      _email.text = _signInEmail ?? profile?['email'] as String? ?? '';
      final countries = await client
          .from('countries')
          .select('id, name, iso_code')
          .eq('is_active', true)
          .order('name');
      _countries = countries
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final preferred = profile?['default_country_id'] as String?;
      _countryId =
          preferred != null &&
              _countries.any((row) => row['id'].toString() == preferred)
          ? preferred
          : (_countries.isNotEmpty ? _countries.first['id'].toString() : null);
      _photoOnFile =
          (profile?['avatar_url'] as String?)?.trim().isNotEmpty ?? false;
      if (widget.editing) await _loadPhotoUrl(client, profile?['avatar_url']);
      _documentTypes = await client
          .from('document_types')
          .select('id, code, country_id')
          .eq('is_active', true);
      // Without its types a document cannot be recorded: say so now, before
      // the driver fills everything in.
      _requireDocumentTypes();
      if (uid != null) await _loadSaved(client, uid);
      await _loadCountryContext();
      if (widget.editing) {
        _step = _furthestStep = _reviewStep;
        _loadedAnswers = _answers;
      }
    } catch (error) {
      _loadError = _friendlyError(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The photo on file, to show in the form. The form works without it.
  Future<void> _loadPhotoUrl(SupabaseClient client, Object? avatar) async {
    final path = avatar?.toString().trim() ?? '';
    if (path.isEmpty) return;
    if (path.startsWith('http')) {
      _photoUrl = path;
      return;
    }
    try {
      _photoUrl = await client.storage
          .from('profile-photos')
          .createSignedUrl(path, 60 * 60);
    } catch (_) {
      _photoUrl = null;
    }
  }

  /// Everything entered, to tell whether leaving would lose a change.
  String get _answers => [
    for (final field in [
      _firstName,
      _lastName,
      _phone,
      _email,
      _nationalId,
      _licenceNumber,
      _registration,
      _capacity,
      _year,
      _color,
      _insuranceProvider,
      _insurancePolicy,
    ])
      field.text.trim(),
    _isoDate(_licenceExpiry),
    _isoDate(_insuranceExpiry),
    _vehicleTypeId,
    _makeId,
    _modelId,
    _profilePhoto != null,
    _vehiclePhotos.length,
    for (final photo in _documents.values) photo != null,
  ].join('\n');

  /// Catalogue type ids by code, for the chosen country.
  Map<String, String> _requireDocumentTypes() {
    final ids = <String, String>{};
    for (final row in _documentTypes) {
      final country = row['country_id']?.toString();
      if (country != null && country != _countryId) continue;
      final code = row['code'].toString();
      if (country != null || !ids.containsKey(code)) {
        ids[code] = row['id'].toString();
      }
    }
    if (!applicationDocumentCodes.every(ids.containsKey)) {
      throw StateError(
        tr(
          'SafeShift cannot receive driver documents right now. Please contact support.',
          'SafeShift haiwezi kupokea nyaraka za madereva kwa sasa. Tafadhali wasiliana na msaada.',
        ),
      );
    }
    return ids;
  }

  /// Picks up an application that was started but not finished.
  Future<void> _loadSaved(SupabaseClient client, String uid) async {
    final driver = await client
        .from('drivers')
        .select('country_id, licence_number, licence_expiry')
        .eq('id', uid)
        .maybeSingle();
    _driverExists = driver != null;
    if (driver == null) return;
    final country = driver['country_id']?.toString();
    if (_countries.any((row) => row['id'].toString() == country)) {
      _countryId = country;
    }
    _licenceNumber.text = driver['licence_number'] as String? ?? '';
    _licenceExpiry = DateTime.tryParse('${driver['licence_expiry'] ?? ''}');

    void restore(List<Map<String, dynamic>> rows) {
      for (final row in rows) {
        final code = (row['document_types'] as Map?)?['code'] as String?;
        if (code == null || !_documents.containsKey(code)) continue;
        _documentIds[code] = row['id'].toString();
        _documentDetails[code] = row;
        final number = row['document_number'] as String? ?? '';
        if (code == 'national_id') _nationalId.text = number;
        if (code == 'insurance_certificate') {
          _insurancePolicy.text = number;
          _insuranceProvider.text = row['issuer'] as String? ?? '';
          _insuranceExpiry = DateTime.tryParse('${row['expires_at'] ?? ''}');
        }
      }
    }

    const columns =
        'id, document_number, expires_at, issuer, document_types(code)';
    restore(
      await client
          .from('driver_documents')
          .select(columns)
          .eq('driver_id', uid)
          .eq('is_current', true),
    );
    final requests = await client
        .from('verification_requests')
        .select('id')
        .eq('driver_id', uid)
        .inFilter('status', ['pending', 'in_review'])
        .limit(1);
    _savedDriverRequest = requests.isNotEmpty;

    final vehicle = await client
        .from('vehicles')
        .select(
          'id, vehicle_type_id, registration_number, capacity_kg, year, '
          'color, make_id, model_id, photo_urls, verification_status',
        )
        .eq('owner_profile_id', uid)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    if (vehicle == null) return;
    final vehicleId = vehicle['id'].toString();
    _savedVehicleId = vehicleId;
    _vehicleLocked = !isEditableStatus(
      vehicle['verification_status'] as String?,
    );
    _vehicleTypeId = vehicle['vehicle_type_id']?.toString();
    _makeId = vehicle['make_id']?.toString();
    _modelId = vehicle['model_id']?.toString();
    _registration.text = vehicle['registration_number'] as String? ?? '';
    _capacity.text = '${vehicle['capacity_kg'] ?? ''}';
    _year.text = '${vehicle['year'] ?? ''}';
    _color.text = vehicle['color'] as String? ?? '';
    _vehiclePhotosOnFile = [
      for (final path in vehicle['photo_urls'] as List? ?? const []) '$path',
    ];
    restore(
      await client
          .from('vehicle_documents')
          .select(columns)
          .eq('vehicle_id', vehicleId)
          .eq('is_current', true),
    );
    final vehicleRequests = await client
        .from('verification_requests')
        .select('id')
        .eq('vehicle_id', vehicleId)
        .inFilter('status', ['pending', 'in_review'])
        .limit(1);
    _savedVehicleRequest = _vehicleLocked || vehicleRequests.isNotEmpty;
  }

  bool _hasDocument(String code) =>
      _documents[code] != null || _documentIds.containsKey(code);

  Future<void> _loadCountryContext() async {
    final client = ref.read(supabaseProvider);
    _cityId = null;
    if (_countryId != null) {
      final city = await client
          .from('cities')
          .select('id')
          .eq('country_id', _countryId!)
          .eq('is_active', true)
          .order('name')
          .limit(1)
          .maybeSingle();
      _cityId = city?['id'] as String?;
    }
    _vehicleTypes = await CatalogRepository(client)
        .getVehicleTypes(countryId: _countryId ?? '');
    if (_vehicleLocked ||
        _vehicleTypes.any((row) => row.id == _vehicleTypeId)) {
      return;
    }
    // A saved type that is no longer offered is chosen again, not guessed.
    _vehicleTypeId = _vehicleTypeId != null && _savedVehicleId != null
        ? null
        : _vehicleTypes.firstOrNull?.id;
  }

  Future<void> _onCountryChanged(String? value) async {
    if (value == null || value == _countryId) return;
    setState(() => _countryId = value);
    try {
      await _loadCountryContext();
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, _friendlyError(error));
    }
    if (mounted) setState(() {});
  }

  // -------------------------------------------------------------------------
  // Validation
  // -------------------------------------------------------------------------

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  String? _expiryProblem(DateTime? value, String what) {
    if (value == null) {
      return tr('Choose the expiry date', 'Chagua tarehe ya kuisha');
    }
    if (value.isBefore(_today)) {
      return tr('This $what has expired', '$what hii imeisha muda');
    }
    return null;
  }

  /// What is missing or wrong on a step, by field.
  Map<String, String> _problems(int step) {
    final problems = <String, String>{};
    void need(String key, bool ok, String message) {
      if (!ok) problems[key] = message;
    }

    switch (step) {
      case _photoStep:
        need(
          'profilePhoto',
          _profilePhoto != null || _photoOnFile,
          tr('Add a photo of your face', 'Ongeza picha ya uso wako'),
        );
        need(
          'firstName',
          _firstName.text.trim().isNotEmpty,
          tr('Enter your first name', 'Weka jina lako la kwanza'),
        );
        // Approval asks for both names, five letters or more in all.
        need(
          'lastName',
          _lastName.text.trim().isNotEmpty && _fullName.length >= 5,
          _lastName.text.trim().isEmpty
              ? tr('Enter your last name', 'Weka jina lako la mwisho')
              : tr(
                  'Enter your full name as on your ID',
                  'Weka jina lako kamili kama kwenye kitambulisho',
                ),
        );
        if (_signInPhone == null) {
          final phone = checkPhone(_phone.text);
          need(
            'phone',
            phone.isValid,
            phone.error ??
                tr('Enter your phone number', 'Weka namba yako ya simu'),
          );
        }
        need(
          'email',
          _signInEmail != null || Validators.isValidEmail(_email.text.trim()),
          tr('Enter a valid email address', 'Weka barua pepe sahihi'),
        );
      case _identityStep:
        need(
          'nationalId',
          _nationalId.text.trim().isNotEmpty,
          tr(
            'Enter your national ID number',
            'Weka namba yako ya kitambulisho cha taifa',
          ),
        );
        need(
          'national_id',
          _hasDocument('national_id'),
          tr('Add a photo of your ID', 'Ongeza picha ya kitambulisho chako'),
        );
        need(
          'licenceNumber',
          _licenceNumber.text.trim().isNotEmpty,
          tr('Enter your licence number', 'Weka namba ya leseni yako'),
        );
        final licence = _expiryProblem(_licenceExpiry, 'licence');
        if (licence != null) problems['licenceExpiry'] = licence;
        need(
          'driving_licence',
          _hasDocument('driving_licence'),
          tr('Add a photo of your licence', 'Ongeza picha ya leseni yako'),
        );
      case _vehicleStep:
        need(
          'country',
          _countryId != null,
          tr('Choose your operating country', 'Chagua nchi unayofanyia kazi'),
        );
        need(
          'vehicleType',
          _vehicleTypeId != null,
          _vehicleTypes.isEmpty
              ? tr(
                  'No vehicle types for this country yet',
                  'Bado hakuna aina za magari kwa nchi hii',
                )
              : tr('Choose your vehicle type', 'Chagua aina ya gari lako'),
        );
        need(
          'registration',
          _registration.text.trim().isNotEmpty,
          tr('Enter the plate number', 'Weka namba ya usajili wa gari'),
        );
        need(
          'capacity',
          (double.tryParse(_capacity.text.trim()) ?? 0) > 0,
          tr(
            'Enter how many kg it can carry',
            'Weka kilo ngapi linaweza kubeba',
          ),
        );
        // Approval asks for both; make and model stay optional. An approved
        // vehicle's details are not shown here, so they are not asked for.
        if (!_vehicleLocked) {
          final year = int.tryParse(_year.text.trim());
          need(
            'year',
            year != null && year >= 1950 && year <= DateTime.now().year + 1,
            tr('Enter a valid year', 'Weka mwaka sahihi'),
          );
          need(
            'color',
            _color.text.trim().length >= 3,
            tr('Enter the colour', 'Weka rangi'),
          );
        }
        need(
          'vehiclePhotos',
          _vehiclePhotos.isNotEmpty || _vehiclePhotosOnFile.isNotEmpty,
          tr(
            'Add at least one photo of your vehicle',
            'Ongeza angalau picha moja ya gari lako',
          ),
        );
        need(
          'vehicle_registration',
          _hasDocument('vehicle_registration'),
          tr(
            'Add a photo of the registration card',
            'Ongeza picha ya kadi ya usajili',
          ),
        );
      case _insuranceStep:
        need(
          'insuranceProvider',
          _insuranceProvider.text.trim().isNotEmpty,
          tr('Enter the insurance company', 'Weka kampuni ya bima'),
        );
        need(
          'insurancePolicy',
          _insurancePolicy.text.trim().isNotEmpty,
          tr('Enter the policy number', 'Weka namba ya bima'),
        );
        final insurance = _expiryProblem(_insuranceExpiry, 'insurance');
        if (insurance != null) problems['insuranceExpiry'] = insurance;
        need(
          'insurance_certificate',
          _hasDocument('insurance_certificate'),
          tr('Add a photo of the certificate', 'Ongeza picha ya cheti'),
        );
      case _reviewStep:
        need(
          'confirm',
          _confirmed,
          tr(
            'Confirm your details are true to submit',
            'Thibitisha kuwa taarifa zako ni za kweli ili kutuma',
          ),
        );
    }
    return problems;
  }

  /// The error to show under a field, once the driver has tried to continue.
  String? _error(int step, String key) =>
      _attempted.contains(step) ? _problems(step)[key] : null;

  void _refresh([Object? _]) {
    if (_attempted.isNotEmpty) setState(() {});
  }

  // -------------------------------------------------------------------------
  // Navigation between steps
  // -------------------------------------------------------------------------

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      if (step > _furthestStep) _furthestStep = step;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _next() {
    _attempted.add(_step);
    if (_problems(_step).isNotEmpty) {
      HapticFeedback.mediumImpact();
      setState(() {});
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    if (_step == _reviewStep) {
      _submit();
    } else {
      _goTo(widget.editing ? _reviewStep : _step + 1);
    }
  }

  void _back() {
    if (_saving) return;
    if (widget.editing) {
      _step == _reviewStep ? _leaveEditing() : _goTo(_reviewStep);
    } else if (_step > 0) {
      _goTo(_step - 1);
    }
  }

  Future<void> _leaveEditing() async {
    if (!_loading && _loadError == null && _answers != _loadedAnswers) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('Discard changes?', 'Uache mabadiliko?')),
          content: Text(
            tr(
              'Your changes have not been sent.',
              'Mabadiliko yako hayajatumwa.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Keep editing', 'Endelea kuhariri')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Discard', 'Acha')),
            ),
          ],
        ),
      );
      if (leave != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Sign out?', 'Utoke?')),
        content: Text(
          tr(
            'What you have entered here will not be saved.',
            'Ulichoweka hapa hakitahifadhiwa.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Stay', 'Baki')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Sign out', 'Toka')),
          ),
        ],
      ),
    );
    if (confirm == true) await ref.read(authProvider.notifier).signOut();
  }

  // -------------------------------------------------------------------------
  // Picking
  // -------------------------------------------------------------------------

  Future<void> _pickProfilePhoto() async {
    final photo = await pickProfilePhoto(context);
    if (photo != null && mounted) setState(() => _profilePhoto = photo);
  }

  Future<void> _pickDocument(String code) async {
    final photo = await pickDocumentPhoto(context);
    if (photo != null && mounted) {
      setState(() {
        _documents[code] = photo;
        _savedDocuments.remove(code);
      });
    }
  }

  Future<void> _addVehiclePhotos() async {
    final photos = await pickVehiclePhotos(
      context,
      limit: maxVehiclePhotos - _vehiclePhotoCount,
    );
    if (photos.isNotEmpty && mounted) {
      setState(() {
        _vehiclePhotos.addAll(photos);
        _savedVehiclePhotos = false;
      });
    }
  }

  Future<void> _pickExpiry(
    DateTime? current,
    ValueChanged<DateTime> onPicked,
  ) async {
    FocusScope.of(context).unfocus();
    final value = await showDatePicker(
      context: context,
      initialDate: current ?? _today.add(const Duration(days: 365)),
      firstDate: _today,
      lastDate: DateTime(2100),
      helpText: tr('Expiry date', 'Tarehe ya kuisha'),
    );
    if (value != null) setState(() => onPicked(value));
  }

  // -------------------------------------------------------------------------
  // Submitting
  // -------------------------------------------------------------------------

  void _progress(String label, double value) {
    if (mounted) {
      setState(() {
        _savingLabel = label;
        _savingProgress = value;
      });
    }
  }

  Future<void> _submit() async {
    for (var step = 0; step < _reviewStep; step++) {
      if (_problems(step).isNotEmpty) {
        _attempted.add(step);
        _goTo(step);
        AppSnackbar.showError(
          context,
          tr(
            'Some details are missing here.',
            'Baadhi ya taarifa hazipo hapa.',
          ),
        );
        return;
      }
    }
    final client = ref.read(supabaseProvider);
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      AppSnackbar.showError(
        context,
        tr('Sign in again to continue.', 'Ingia tena ili kuendelea.'),
      );
      return;
    }
    final router = GoRouter.of(context);
    setState(() => _saving = true);
    try {
      if (widget.editing) await _checkStillEditable(client, uid);
      final typeIds = _requireDocumentTypes();
      await _saveContact(client, uid);
      if (!_savedProfile) {
        _progress(tr('Saving your photo…', 'Inahifadhi picha yako…'), 0.05);
        if (!_driverExists) {
          await client
              .from('profiles')
              .update({'default_country_id': _countryId})
              .eq('id', uid);
        }
        if (_profilePhoto != null) {
          await uploadProfilePhoto(client, uid, _profilePhoto!);
        }
        _savedProfile = true;
      }

      _progress(
        _driverExists
            ? tr('Saving your details…', 'Inahifadhi taarifa zako…')
            : tr(
                'Creating your driver account…',
                'Inaunda akaunti yako ya dereva…',
              ),
        0.15,
      );
      // Country and city are set once, when the record is created.
      final licence = {
        'licence_number': _licenceNumber.text.trim(),
        'licence_expiry': _isoDate(_licenceExpiry),
      };
      if (_driverExists) {
        await client.from('drivers').update(licence).eq('id', uid);
      } else {
        await client.from('drivers').insert({
          ...licence,
          'id': uid,
          'country_id': _countryId,
          'home_city_id': _cityId,
          'licence_country_id': _countryId,
          'verification_status': 'pending',
        });
        _driverExists = true;
      }

      final vehicleDetails = {
        'vehicle_type_id': _vehicleTypeId,
        'registration_number': _registration.text.trim().toUpperCase(),
        'capacity_kg': double.parse(_capacity.text.trim()),
        'year': int.tryParse(_year.text.trim()),
        'color': _color.text.trim(),
        'make_id': _makeId,
        'model_id': _modelId,
      };
      if (_savedVehicleId == null) {
        _progress(tr('Adding your vehicle…', 'Inaongeza gari lako…'), 0.25);
        final vehicle = await client
            .from('vehicles')
            .insert({
              ...vehicleDetails,
              'country_id': _countryId,
              'home_city_id': _cityId,
              'registration_country_id': _countryId,
              'primary_driver_id': uid,
              'owner_type': 'individual',
              'owner_profile_id': uid,
              'verification_status': 'pending',
            })
            .select('id')
            .single();
        _savedVehicleId = vehicle['id'] as String;
      } else if (!_vehicleLocked) {
        await client
            .from('vehicles')
            .update(vehicleDetails)
            .eq('id', _savedVehicleId!);
      }
      final vehicleId = _savedVehicleId!;

      if (!_savedVehiclePhotos) {
        _progress(
          tr('Uploading vehicle photos…', 'Inapakia picha za gari…'),
          0.35,
        );
        if (_vehiclePhotos.isNotEmpty) {
          await addVehiclePhotos(
            client,
            vehicleId,
            _vehiclePhotos,
            existing: _vehiclePhotosOnFile,
          );
        }
        _savedVehiclePhotos = true;
      }

      final numbers = <String, String>{
        'national_id': _nationalId.text.trim(),
        'driving_licence': _licenceNumber.text.trim(),
        'vehicle_registration': _registration.text.trim().toUpperCase(),
        'insurance_certificate': _insurancePolicy.text.trim(),
      };
      final expiries = <String, DateTime?>{
        'driving_licence': _licenceExpiry,
        'insurance_certificate': _insuranceExpiry,
      };
      const codes = applicationDocumentCodes;
      for (var i = 0; i < codes.length; i++) {
        final code = codes[i];
        _progress(
          tr(
            'Uploading documents (${i + 1} of ${codes.length})…',
            'Inapakia nyaraka (${i + 1} kati ya ${codes.length})…',
          ),
          0.45 + 0.4 * (i / codes.length),
        );
        // A retry does not upload the same photo twice, but still saves the
        // numbers and dates, which may have changed since.
        final photo = _savedDocuments.contains(code) ? null : _documents[code];
        final isDriverDoc = driverDocumentCodes.contains(code);
        final table = isDriverDoc ? 'driver_documents' : 'vehicle_documents';
        final details = <String, dynamic>{
          'document_number': numbers[code],
          'expires_at': _isoDate(expiries[code]),
          if (code == 'insurance_certificate')
            'issuer': _insuranceProvider.text.trim(),
        };
        if (photo != null) {
          final path =
              '${isDriverDoc ? uid : vehicleId}/${DateTime.now().microsecondsSinceEpoch}_$code.${photo.extension}';
          await client.storage
              .from(isDriverDoc ? 'driver-documents' : 'vehicle-documents')
              .uploadBinary(
                path,
                photo.bytes,
                fileOptions: FileOptions(
                  contentType: photo.mimeType,
                  upsert: false,
                ),
              );
          details.addAll({
            'file_path': path,
            'file_mime_type': photo.mimeType,
            'file_size_bytes': photo.bytes.length,
          });
        }
        // One current document per type: a replacement updates the record.
        final existingId = _documentIds[code];
        if (existingId != null) {
          final updated = await client
              .from(table)
              .update(details)
              .eq('id', existingId)
              .eq('verification_status', 'pending')
              .select('id');
          // Staff already decided on this one: never drop a change silently.
          final before = _documentDetails[code];
          if (updated.isEmpty &&
              details.entries.any((e) => before?[e.key] != e.value)) {
            throw StateError(
              tr(
                'A document SafeShift has already checked cannot be changed here. Contact support.',
                'Hati ambayo SafeShift imeshaikagua haiwezi kubadilishwa hapa. Wasiliana na msaada.',
              ),
            );
          }
        } else {
          final saved = await client
              .from(table)
              .insert({
                ...details,
                if (isDriverDoc) 'driver_id': uid else 'vehicle_id': vehicleId,
                'document_type_id': typeIds[code],
                'verification_status': 'pending',
              })
              .select('id')
              .single();
          _documentIds[code] = saved['id'].toString();
        }
        _savedDocuments.add(code);
      }

      _progress(tr('Sending for review…', 'Inatuma kwa ukaguzi…'), 0.9);
      if (!_savedDriverRequest) {
        await client.from('verification_requests').insert({
          'request_type': 'driver_verification',
          'driver_id': uid,
          'requested_by': uid,
          'status': 'pending',
          'priority': 'normal',
        });
        _savedDriverRequest = true;
      }
      if (!_savedVehicleRequest) {
        await client.from('verification_requests').insert({
          'request_type': 'vehicle_verification',
          'vehicle_id': vehicleId,
          'requested_by': uid,
          'status': 'pending',
          'priority': 'normal',
        });
        _savedVehicleRequest = true;
      }

      _progress(tr('Done', 'Imekamilika'), 1);
      await ref.read(authProvider.notifier).refreshProfile();
      if (widget.editing) {
        if (!mounted) return;
        ref.invalidate(driverApplicationProvider);
        ref.invalidate(driverProfileStateProvider);
        // These two show their cached copy first, so refresh them fully.
        await Future.wait([
          ref.read(vehicleStateProvider.notifier).refresh(),
          ref.read(documentsStateProvider.notifier).refresh(),
        ]);
        if (!mounted) return;
        AppSnackbar.showSuccess(
          context,
          tr('Your changes were sent.', 'Mabadiliko yako yametumwa.'),
        );
        Navigator.of(context).pop();
        return;
      }
      router.go('/home');
      router.push('/verification');
    } catch (error) {
      if (mounted) {
        AppSnackbar.showError(
          context,
          tr(
            '${_friendlyError(error)} Your details are kept — tap Submit to try again.',
            '${_friendlyError(error)} Taarifa zako zimehifadhiwa — gusa Tuma kujaribu tena.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _savingLabel = null;
          _savingProgress = null;
        });
      }
    }
  }

  static List<String> _nameParts(String? name) =>
      (name ?? '').trim().split(RegExp(r'\s+'));

  String get _fullName =>
      _nameParts('${_firstName.text} ${_lastName.text}').join(' ');

  /// Saves the driver's name and the contact they typed in. The one they signed in with is
  /// already on their profile.
  Future<void> _saveContact(SupabaseClient client, String uid) async {
    final contact = {
      'full_name': _fullName,
      if (_signInPhone == null) 'phone': checkPhone(_phone.text).e164,
      if (_signInEmail == null) 'email': _email.text.trim().toLowerCase(),
    };
    try {
      await client.from('profiles').update(contact).eq('id', uid);
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
      if (mounted) _goTo(_photoStep);
      throw StateError(
        error.message.contains('phone')
            ? tr(
                'This phone number belongs to another SafeShift account.',
                'Namba hii ya simu ni ya akaunti nyingine ya SafeShift.',
              )
            : tr(
                'This email belongs to another SafeShift account.',
                'Barua pepe hii ni ya akaunti nyingine ya SafeShift.',
              ),
      );
    }
  }

  /// Staff may have approved the driver while the form was open.
  Future<void> _checkStillEditable(SupabaseClient client, String uid) async {
    final row = await client
        .from('drivers')
        .select('verification_status')
        .eq('id', uid)
        .single();
    if (!isEditableStatus(row['verification_status'] as String?)) {
      throw StateError(
        tr(
          'SafeShift has already decided on your application, so these details can no longer be changed here.',
          'SafeShift imeshaamua kuhusu maombi yako, hivyo taarifa hizi haziwezi kubadilishwa hapa tena.',
        ),
      );
    }
  }

  static String? _isoDate(DateTime? value) =>
      value?.toIso8601String().split('T').first;

  // -------------------------------------------------------------------------
  // Building
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.editing && _step == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.editing
                ? tr('Edit your details', 'Hariri taarifa zako')
                : tr('Get verified', 'Thibitishwa'),
          ),
          leading: widget.editing || _step > 0
              ? IconButton(
                  tooltip: tr('Back', 'Rudi'),
                  onPressed: _saving ? null : _back,
                  icon: const Icon(Icons.arrow_back_rounded),
                )
              : null,
          actions: [
            if (!widget.editing)
              PopupMenuButton<String>(
                enabled: !_saving,
                onSelected: (value) {
                  if (value == 'sign_out') _signOut();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'sign_out',
                    child: Text(tr('Sign out', 'Toka')),
                  ),
                ],
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? _LoadFailed(message: _loadError!, onRetry: _load)
            : Column(
                children: [
                  _StepHeader(
                    step: _step,
                    furthest: _furthestStep,
                    complete: (step) => step < _step && _problems(step).isEmpty,
                    onTap: _saving ? null : _goTo,
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => FocusScope.of(context).unfocus(),
                      behavior: HitTestBehavior.translucent,
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(
                          AppSizes.lg,
                          AppSizes.md,
                          AppSizes.lg,
                          AppSizes.xl,
                        ),
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: KeyedSubtree(
                              key: ValueKey(_step),
                              child: switch (_step) {
                                _photoStep => _photoStepView(),
                                _identityStep => _identityStepView(),
                                _vehicleStep => _vehicleStepView(),
                                _insuranceStep => _insuranceStepView(),
                                _ => _reviewStepView(),
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
        bottomNavigationBar: _loading || _loadError != null
            ? null
            : _bottomBar(),
      ),
    );
  }

  Widget _bottomBar() {
    final last = _step == _reviewStep;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSizes.lg,
          AppSizes.sm,
          AppSizes.lg,
          AppSizes.md,
        ),
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(top: BorderSide(color: context.colors.outlineVariant)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_saving) ...[
              LinearProgressIndicator(
                value: _savingProgress,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: AppSizes.xs),
              Text(
                _savingLabel ?? tr('Submitting…', 'Inatuma…'),
                style: TextStyles.caption.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSizes.sm),
            ],
            Row(
              children: [
                if (_step > 0 && !widget.editing) ...[
                  OutlinedButton(
                    onPressed: _saving ? null : _back,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, AppSizes.buttonHeight),
                    ),
                    child: Text(tr('Back', 'Rudi')),
                  ),
                  const SizedBox(width: AppSizes.sm),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _next,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, AppSizes.buttonHeight),
                    ),
                    child: Text(
                      last
                          ? (_saving
                                ? tr('Submitting…', 'Inatuma…')
                                : widget.editing
                                ? tr('Send changes', 'Tuma mabadiliko')
                                : tr(
                                    'Submit for verification',
                                    'Tuma kwa uthibitisho',
                                  ))
                          : widget.editing
                          ? tr('Done', 'Tayari')
                          : tr('Continue', 'Endelea'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- Step 1: about you -------------------------------------------------------

  Widget _photoStepView() {
    final error = _error(_photoStep, 'profilePhoto');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepIntro(
          title: tr('About you', 'Kukuhusu'),
          body: tr(
            'Customers see this photo so they know who is arriving. SafeShift staff also match it to your ID.',
            'Wateja huona picha hii ili wajue nani anakuja. Wafanyakazi wa SafeShift pia huilinganisha na kitambulisho chako.',
          ),
        ),
        const SizedBox(height: AppSizes.lg),
        Center(
          child: GestureDetector(
            onTap: _pickProfilePhoto,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ProfilePhotoAvatar(
                  bytes: _profilePhoto?.bytes,
                  url: _photoUrl,
                  radius: 72,
                  missing: error != null,
                ),
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: context.colors.primary,
                    child: Icon(
                      Icons.photo_camera_rounded,
                      size: 20,
                      color: context.colors.onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSizes.sm),
          Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyles.caption.copyWith(color: context.colors.error),
          ),
        ],
        const SizedBox(height: AppSizes.md),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: _pickProfilePhoto,
            icon: Icon(
              _profilePhoto == null && !_photoOnFile
                  ? Icons.photo_camera_front_outlined
                  : Icons.refresh_rounded,
            ),
            label: Text(
              _profilePhoto == null && !_photoOnFile
                  ? tr('Add your photo', 'Ongeza picha yako')
                  : tr('Retake photo', 'Piga picha upya'),
            ),
          ),
        ),
        const SizedBox(height: AppSizes.lg),
        _Tip(
          icon: Icons.wb_sunny_outlined,
          text: tr(
            'Face the camera in good light',
            'Angalia kamera kwenye mwanga mzuri',
          ),
        ),
        _Tip(
          icon: Icons.face_retouching_off_outlined,
          text: tr(
            'No sunglasses, hats or filters',
            'Bila miwani ya jua, kofia au vichujio',
          ),
        ),
        _Tip(
          icon: Icons.person_outline,
          text: tr('Only you in the photo', 'Wewe peke yako kwenye picha'),
        ),
        const SizedBox(height: AppSizes.lg),
        ..._contactFields(),
      ],
    );
  }

  List<Widget> _contactFields() {
    final phoneError = _error(_photoStep, 'phone');
    // The phone field judges a full-length number itself.
    final phoneIsShort = _phone.text.replaceAll(RegExp(r'\D'), '').length < 9;
    return [
      TextField(
        controller: _firstName,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
        autofillHints: const [AutofillHints.givenName],
        onChanged: _refresh,
        decoration: InputDecoration(
          labelText: tr('First name', 'Jina la kwanza'),
          prefixIcon: const Icon(Icons.person_outline),
          errorText: _error(_photoStep, 'firstName'),
        ),
      ),
      const SizedBox(height: AppSizes.sm),
      TextField(
        controller: _lastName,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
        autofillHints: const [AutofillHints.familyName],
        onChanged: _refresh,
        decoration: InputDecoration(
          labelText: tr('Last name', 'Jina la mwisho'),
          prefixIcon: const Icon(Icons.person_outline),
          helperText: tr('As on your ID', 'Kama kwenye kitambulisho chako'),
          errorText: _error(_photoStep, 'lastName'),
        ),
      ),
      const SizedBox(height: AppSizes.sm),
      if (_signInPhone != null)
        _SignInContact(
          label: tr('Phone number', 'Namba ya simu'),
          value: _signInPhone!,
          icon: Icons.phone_outlined,
        )
      else ...[
        PhoneNumberField(
          controller: _phone,
          textInputAction: TextInputAction.next,
          onChanged: _refresh,
        ),
        if (phoneError != null && phoneIsShort) _ErrorLine(phoneError),
      ],
      const SizedBox(height: AppSizes.sm),
      if (_signInEmail != null)
        _SignInContact(
          label: tr('Email', 'Barua pepe'),
          value: _signInEmail!,
          icon: Icons.mail_outline_rounded,
        )
      else
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          onChanged: _refresh,
          decoration: InputDecoration(
            labelText: tr('Email', 'Barua pepe'),
            prefixIcon: const Icon(Icons.mail_outline_rounded),
            errorText: _error(_photoStep, 'email'),
          ),
        ),
    ];
  }

  // --- Step 2: identity ----------------------------------------------------

  Widget _identityStepView() {
    const step = _identityStep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepIntro(
          title: tr('Your ID and licence', 'Kitambulisho na leseni yako'),
          body: tr(
            'Enter the details exactly as they appear on the cards.',
            'Weka taarifa kama zinavyoonekana kwenye kadi.',
          ),
        ),
        const SizedBox(height: AppSizes.lg),
        TextField(
          controller: _nationalId,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.characters,
          onChanged: _refresh,
          decoration: InputDecoration(
            labelText: tr(
              'National ID number',
              'Namba ya kitambulisho cha taifa',
            ),
            prefixIcon: const Icon(Icons.badge_outlined),
            errorText: _error(step, 'nationalId'),
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        _DocumentPicker(
          label: tr(
            'Photo of your national ID',
            'Picha ya kitambulisho chako cha taifa',
          ),
          hint: tr(
            'Front side, all four corners visible',
            'Upande wa mbele, pembe zote nne zionekane',
          ),
          photo: _documents['national_id'],
          onFile: _documentIds.containsKey('national_id'),
          error: _error(step, 'national_id'),
          onTap: () => _pickDocument('national_id'),
        ),
        const SizedBox(height: AppSizes.lg),
        TextField(
          controller: _licenceNumber,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.characters,
          onChanged: _refresh,
          decoration: InputDecoration(
            labelText: tr(
              'Driving licence number',
              'Namba ya leseni ya udereva',
            ),
            prefixIcon: const Icon(Icons.drive_eta_outlined),
            errorText: _error(step, 'licenceNumber'),
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        _DateField(
          label: tr('Licence expiry date', 'Tarehe ya kuisha kwa leseni'),
          value: _licenceExpiry,
          error: _error(step, 'licenceExpiry'),
          onTap: () =>
              _pickExpiry(_licenceExpiry, (value) => _licenceExpiry = value),
        ),
        const SizedBox(height: AppSizes.sm),
        _DocumentPicker(
          label: tr(
            'Photo of your driving licence',
            'Picha ya leseni yako ya udereva',
          ),
          hint: tr(
            'The side with your photo and number',
            'Upande wenye picha yako na namba',
          ),
          photo: _documents['driving_licence'],
          onFile: _documentIds.containsKey('driving_licence'),
          error: _error(step, 'driving_licence'),
          onTap: () => _pickDocument('driving_licence'),
        ),
      ],
    );
  }

  // --- Step 3: vehicle -----------------------------------------------------

  Widget _vehicleStepView() {
    const step = _vehicleStep;
    final photosError = _error(step, 'vehiclePhotos');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepIntro(title: tr('Your vehicle', 'Gari lako')),
        const SizedBox(height: AppSizes.lg),
        DropdownButtonFormField<String>(
          initialValue: _countryId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: tr('Operating country', 'Nchi ya kazi'),
            prefixIcon: const Icon(Icons.public_outlined),
            errorText:
                _error(step, 'country') ??
                (_countries.isEmpty
                    ? tr(
                        'No operating countries yet. Contact support.',
                        'Bado hakuna nchi za kazi. Wasiliana na msaada.',
                      )
                    : null),
          ),
          items: [
            for (final row in _countries)
              DropdownMenuItem(
                value: row['id'].toString(),
                child: Text(row['name'].toString()),
              ),
          ],
          onChanged: _countries.isEmpty || _driverExists
              ? null
              : _onCountryChanged,
        ),
        const SizedBox(height: AppSizes.sm),
        if (_vehicleLocked)
          _Tip(
            icon: Icons.lock_outline_rounded,
            text: tr(
              'SafeShift has already checked this vehicle. Contact support to change its details.',
              'SafeShift imeshakagua gari hili. Wasiliana na msaada kubadilisha taarifa zake.',
            ),
          )
        else
          ..._vehicleDetailFields(step),
        const SizedBox(height: AppSizes.lg),
        _FieldLabel(
          title: tr('Vehicle photos', 'Picha za gari'),
          hint: tr(
            'The whole vehicle with the plate visible. $_vehiclePhotoCount of $maxVehiclePhotos added.',
            'Gari zima na namba ya usajili ionekane. Picha $_vehiclePhotoCount kati ya $maxVehiclePhotos zimeongezwa.',
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        Wrap(
          spacing: AppSizes.sm,
          runSpacing: AppSizes.sm,
          children: [
            for (final (index, photo) in _vehiclePhotos.indexed)
              VehiclePhotoThumb(
                bytes: photo.bytes,
                onRemove: () => setState(() {
                  _vehiclePhotos.removeAt(index);
                  _savedVehiclePhotos = false;
                }),
              ),
            if (_vehiclePhotoCount < maxVehiclePhotos)
              AddVehiclePhotoTile(
                onTap: _addVehiclePhotos,
                missing: photosError != null,
              ),
          ],
        ),
        if (photosError != null) _ErrorLine(photosError),
        const SizedBox(height: AppSizes.lg),
        _DocumentPicker(
          label: tr(
            'Photo of the registration card',
            'Picha ya kadi ya usajili',
          ),
          hint: tr(
            'The vehicle logbook or registration certificate',
            'Kadi ya gari au cheti cha usajili',
          ),
          photo: _documents['vehicle_registration'],
          onFile: _documentIds.containsKey('vehicle_registration'),
          error: _error(step, 'vehicle_registration'),
          onTap: () => _pickDocument('vehicle_registration'),
        ),
      ],
    );
  }

  List<Widget> _vehicleDetailFields(int step) => [
    DropdownButtonFormField<String>(
      key: ValueKey('vehicle-type-$_countryId'),
      initialValue: _vehicleTypeId,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: tr('Vehicle type', 'Aina ya gari'),
        errorText: _error(step, 'vehicleType'),
      ),
      items: [
        for (final row in _vehicleTypes)
          DropdownMenuItem(
            value: row.id,
            child: Row(
              children: [
                CatalogIcon(
                  iconUrl: row.iconUrl,
                  supabaseUrl: _iconBaseUrl,
                  fallbackIcon: Icons.local_shipping_outlined,
                  size: 20,
                  width: 36,
                  height: 24,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: _vehicleTypes.isEmpty
          ? null
          : (value) => setState(() => _vehicleTypeId = value),
    ),
    if (_countryId != null && _vehicleTypes.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: AppSizes.xs),
        child: CatalogEmptyNotice(
          kind: CatalogKind.vehicles,
          message: tr(
            'No vehicle categories are published for this country. Contact support to get one added.',
            'Hakuna aina za magari zilizochapishwa kwa nchi hii. Wasiliana na msaada ili iongezwe.',
          ),
        ),
      ),
    const SizedBox(height: AppSizes.sm),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: TextField(
            controller: _registration,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.characters,
            onChanged: _refresh,
            decoration: InputDecoration(
              labelText: tr('Plate number', 'Namba ya usajili'),
              errorText: _error(step, 'registration'),
            ),
          ),
        ),
        const SizedBox(width: AppSizes.sm),
        Expanded(
          flex: 2,
          child: TextField(
            controller: _capacity,
            textInputAction: TextInputAction.next,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: _refresh,
            decoration: InputDecoration(
              labelText: tr('Capacity', 'Uwezo wa kubeba'),
              suffixText: 'kg',
              errorText: _error(step, 'capacity'),
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: AppSizes.sm),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _year,
            textInputAction: TextInputAction.next,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: _refresh,
            decoration: InputDecoration(
              labelText: tr('Year', 'Mwaka'),
              errorText: _error(step, 'year'),
            ),
          ),
        ),
        const SizedBox(width: AppSizes.sm),
        Expanded(
          child: TextField(
            controller: _color,
            onChanged: _refresh,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: tr('Colour', 'Rangi'),
              errorText: _error(step, 'color'),
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: AppSizes.sm),
    MakeModelFields(
      client: ref.read(supabaseProvider),
      vehicleTypeId: _vehicleTypeId,
      makeId: _makeId,
      modelId: _modelId,
      onChanged: (makeId, modelId) => setState(() {
        _makeId = makeId;
        _modelId = modelId;
      }),
    ),
  ];

  // --- Step 4: insurance ---------------------------------------------------

  Widget _insuranceStepView() {
    const step = _insuranceStep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepIntro(
          title: tr('Insurance', 'Bima'),
          body: tr(
            'Your vehicle must be insured for commercial goods transport.',
            'Gari lako lazima liwe na bima ya usafirishaji wa mizigo kibiashara.',
          ),
        ),
        const SizedBox(height: AppSizes.lg),
        TextField(
          controller: _insuranceProvider,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.words,
          onChanged: _refresh,
          decoration: InputDecoration(
            labelText: tr('Insurance company', 'Kampuni ya bima'),
            prefixIcon: const Icon(Icons.business_outlined),
            errorText: _error(step, 'insuranceProvider'),
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        TextField(
          controller: _insurancePolicy,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.characters,
          onChanged: _refresh,
          decoration: InputDecoration(
            labelText: tr('Policy number', 'Namba ya bima'),
            prefixIcon: const Icon(Icons.numbers_rounded),
            errorText: _error(step, 'insurancePolicy'),
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        _DateField(
          label: tr('Insurance expiry date', 'Tarehe ya kuisha kwa bima'),
          value: _insuranceExpiry,
          error: _error(step, 'insuranceExpiry'),
          onTap: () => _pickExpiry(
            _insuranceExpiry,
            (value) => _insuranceExpiry = value,
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        _DocumentPicker(
          label: tr(
            'Photo of the insurance certificate',
            'Picha ya cheti cha bima',
          ),
          hint: tr(
            'The page showing the policy number and dates',
            'Ukurasa unaoonyesha namba ya bima na tarehe',
          ),
          photo: _documents['insurance_certificate'],
          onFile: _documentIds.containsKey('insurance_certificate'),
          error: _error(step, 'insurance_certificate'),
          onTap: () => _pickDocument('insurance_certificate'),
        ),
      ],
    );
  }

  // --- Step 5: review ------------------------------------------------------

  Widget _reviewStepView() {
    String? country;
    for (final row in _countries) {
      if (row['id'].toString() == _countryId) country = row['name'].toString();
    }
    String? vehicleType;
    for (final row in _vehicleTypes) {
      if (row.id == _vehicleTypeId) vehicleType = row.name;
    }
    final confirmError = _error(_reviewStep, 'confirm');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepIntro(title: tr('Check and submit', 'Hakiki na utume')),
        const SizedBox(height: AppSizes.lg),
        _ReviewSection(
          title: tr('About you', 'Kukuhusu'),
          complete: _problems(_photoStep).isEmpty,
          onEdit: () => _goTo(_photoStep),
          leading: ProfilePhotoAvatar(
            bytes: _profilePhoto?.bytes,
            url: _photoUrl,
            radius: 22,
          ),
          rows: [
            (tr('Name', 'Jina'), _fullName),
            (tr('Phone', 'Simu'), _phone.text.trim()),
            (tr('Email', 'Barua pepe'), _email.text.trim()),
          ],
        ),
        _ReviewSection(
          title: tr('Identity', 'Utambulisho'),
          complete: _problems(_identityStep).isEmpty,
          onEdit: () => _goTo(_identityStep),
          rows: [
            ('National ID', _nationalId.text.trim()),
            (tr('Licence', 'Leseni'), _licenceNumber.text.trim()),
            (
              tr('Licence expires', 'Leseni inaisha'),
              _licenceExpiry == null ? '' : _dateFormat.format(_licenceExpiry!),
            ),
            (
              tr('Documents', 'Nyaraka'),
              tr(
                '${_photoCount(driverDocumentCodes)} of 2 photos',
                'Picha ${_photoCount(driverDocumentCodes)} kati ya 2',
              ),
            ),
          ],
        ),
        _ReviewSection(
          title: tr('Vehicle', 'Gari'),
          complete: _problems(_vehicleStep).isEmpty,
          onEdit: () => _goTo(_vehicleStep),
          rows: [
            ('Country', country ?? ''),
            (tr('Type', 'Aina'), vehicleType ?? ''),
            (
              tr('Plate', 'Namba ya gari'),
              _registration.text.trim().toUpperCase(),
            ),
            (tr('Capacity', 'Uwezo wa kubeba'), '${_capacity.text.trim()} kg'),
            (tr('Photos', 'Picha'), '$_vehiclePhotoCount'),
          ],
        ),
        _ReviewSection(
          title: tr('Insurance', 'Bima'),
          complete: _problems(_insuranceStep).isEmpty,
          onEdit: () => _goTo(_insuranceStep),
          rows: [
            ('Company', _insuranceProvider.text.trim()),
            (tr('Policy', 'Bima'), _insurancePolicy.text.trim()),
            (
              tr('Expires', 'Inaisha'),
              _insuranceExpiry == null
                  ? ''
                  : _dateFormat.format(_insuranceExpiry!),
            ),
          ],
        ),
        const SizedBox(height: AppSizes.sm),
        CheckboxListTile(
          value: _confirmed,
          onChanged: _saving
              ? null
              : (value) => setState(() => _confirmed = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: Text(
            tr(
              'I confirm these details and documents are true and belong to me.',
              'Nathibitisha kuwa taarifa na nyaraka hizi ni za kweli na ni zangu.',
            ),
            style: TextStyles.body,
          ),
          subtitle: confirmError == null
              ? null
              : Text(
                  confirmError,
                  style: TextStyles.caption.copyWith(
                    color: context.colors.error,
                  ),
                ),
        ),
        const SizedBox(height: AppSizes.sm),
        Container(
          padding: const EdgeInsets.all(AppSizes.md),
          decoration: BoxDecoration(
            color: context.colors.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(AppSizes.borderRadius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.schedule_rounded, color: context.colors.primary),
              const SizedBox(width: AppSizes.sm),
              Expanded(
                child: Text(
                  tr(
                    'SafeShift staff review your application. You can use the app meanwhile, but you can go online and take jobs only once you are approved.',
                    'Wafanyakazi wa SafeShift hukagua maombi yako. Unaweza kutumia programu wakati huo, lakini utaweza kuingia mtandaoni na kupokea kazi baada ya kuidhinishwa tu.',
                  ),
                  style: TextStyles.caption.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _photoCount(List<String> codes) => codes.where(_hasDocument).length;

  int get _vehiclePhotoCount =>
      _vehiclePhotosOnFile.length + _vehiclePhotos.length;
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

/// Numbered steps across the top; finished ones show a tick, and any step
/// already reached can be tapped.
class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.step,
    required this.furthest,
    required this.complete,
    required this.onTap,
  });

  final int step;
  final int furthest;
  final bool Function(int step) complete;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.md,
        AppSizes.sm,
        AppSizes.md,
        AppSizes.md,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _stepTitles.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 18),
                  color: i <= step ? colors.primary : colors.outlineVariant,
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              onTap: onTap != null && i <= furthest && i != step
                  ? () => onTap!(i)
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Column(
                  children: [
                    _StepDot(
                      index: i,
                      current: i == step,
                      done: complete(i),
                      reached: i <= furthest,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _stepTitles[i],
                      style: TextStyles.caption.copyWith(
                        fontSize: 11,
                        fontWeight: i == step
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i == step
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({
    required this.index,
    required this.current,
    required this.done,
    required this.reached,
  });

  final int index;
  final bool current;
  final bool done;
  final bool reached;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final filled = current || done;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? colors.primary : colors.surface,
        border: Border.all(
          width: 2,
          color: filled || reached ? colors.primary : colors.outlineVariant,
        ),
      ),
      alignment: Alignment.center,
      child: done && !current
          ? Icon(Icons.check_rounded, size: 16, color: colors.onPrimary)
          : Text(
              '${index + 1}',
              style: TextStyles.caption.copyWith(
                fontWeight: FontWeight.w700,
                color: filled
                    ? colors.onPrimary
                    : (reached ? colors.primary : colors.onSurfaceVariant),
              ),
            ),
    );
  }
}

class _StepIntro extends StatelessWidget {
  const _StepIntro({required this.title, this.body});
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyles.headline.copyWith(fontSize: 22)),
      if (body != null) ...[
        const SizedBox(height: AppSizes.xs),
        Text(
          body!,
          style: TextStyles.body.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.title, required this.hint});
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyles.title),
      const SizedBox(height: 2),
      Text(
        hint,
        style: TextStyles.caption.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    ],
  );
}

/// The phone or email the driver signed in with: shown, not typed again.
class _SignInContact extends StatelessWidget {
  const _SignInContact({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: Icon(
        Icons.check_circle_rounded,
        color: context.colors.secondary,
      ),
      helperText: tr('From your sign-in', 'Kutoka ulivyoingia kwenye akaunti'),
    ),
    child: Text(value, style: TextStyles.body),
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSizes.xs, left: AppSizes.sm),
    child: Text(
      message,
      style: TextStyles.caption.copyWith(color: context.colors.error),
    ),
  );
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSizes.xs),
    child: Row(
      children: [
        Icon(icon, size: 20, color: context.colors.primary),
        const SizedBox(width: AppSizes.sm),
        Expanded(child: Text(text, style: TextStyles.body)),
      ],
    ),
  );
}

/// A date that opens a picker, styled like the text fields around it.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.error,
    required this.onTap,
  });

  final String label;
  final DateTime? value;
  final String? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppSizes.borderRadius),
    child: InputDecorator(
      isEmpty: value == null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.event_outlined),
        suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
        errorText: error,
      ),
      child: Text(
        value == null ? '' : _dateFormat.format(value!),
        style: TextStyles.body,
      ),
    ),
  );
}

/// A document photo slot: a preview once added, tap to add or replace.
class _DocumentPicker extends StatelessWidget {
  const _DocumentPicker({
    required this.label,
    required this.hint,
    required this.photo,
    required this.onFile,
    required this.error,
    required this.onTap,
  });

  final String label;
  final String hint;
  final PickedPhoto? photo;

  /// Already uploaded on an earlier visit.
  final bool onFile;
  final String? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final added = photo != null || onFile;
    final borderColor = error != null
        ? colors.error
        : added
        ? colors.primary.withValues(alpha: 0.4)
        : colors.outlineVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: added
              ? colors.primary.withValues(alpha: 0.04)
              : colors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            side: BorderSide(color: borderColor),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSizes.sm),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                    child: SizedBox(
                      width: 64,
                      height: 48,
                      child: photo != null
                          ? Image.memory(photo!.bytes, fit: BoxFit.cover)
                          : ColoredBox(
                              color: colors.surfaceContainerHighest,
                              child: Icon(
                                onFile
                                    ? Icons.description_outlined
                                    : Icons.add_a_photo_outlined,
                                color: error != null
                                    ? colors.error
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: AppSizes.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: TextStyles.title),
                        const SizedBox(height: 2),
                        Text(
                          added
                              ? tr(
                                  'Added · tap to replace',
                                  'Imeongezwa · gusa kubadilisha',
                                )
                              : hint,
                          style: TextStyles.caption.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    added ? Icons.check_circle_rounded : Icons.chevron_right,
                    color: added ? colors.primary : colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (error != null) _ErrorLine(error!),
      ],
    );
  }
}

class _ReviewSection extends StatelessWidget {
  const _ReviewSection({
    required this.title,
    required this.complete,
    required this.onEdit,
    required this.rows,
    this.leading,
  });

  final String title;
  final bool complete;
  final VoidCallback onEdit;
  final List<(String, String)> rows;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSizes.sm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSizes.md,
          AppSizes.sm,
          AppSizes.xs,
          AppSizes.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: AppSizes.sm),
                ],
                Icon(
                  complete
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded,
                  size: 20,
                  color: complete ? colors.primary : colors.error,
                ),
                const SizedBox(width: AppSizes.sm),
                Expanded(
                  child: Text(
                    complete
                        ? title
                        : tr(
                            '$title · needs attention',
                            '$title · inahitaji kurekebishwa',
                          ),
                    style: TextStyles.title.copyWith(
                      color: complete ? null : colors.error,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onEdit,
                  child: Text(tr('Edit', 'Hariri')),
                ),
              ],
            ),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.only(
                  top: 2,
                  right: AppSizes.sm,
                  bottom: 2,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(
                        label,
                        style: TextStyles.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        value.isEmpty ? '—' : value,
                        style: TextStyles.body,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSizes.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 48,
            color: context.colors.onSurfaceVariant,
          ),
          const SizedBox(height: AppSizes.md),
          Text(
            tr('Could not load the form', 'Imeshindikana kupakia fomu'),
            style: TextStyles.title.copyWith(fontSize: 18),
          ),
          const SizedBox(height: AppSizes.xs),
          Text(message, textAlign: TextAlign.center, style: TextStyles.body),
          const SizedBox(height: AppSizes.md),
          FilledButton(
            onPressed: onRetry,
            child: Text(tr('Try again', 'Jaribu tena')),
          ),
        ],
      ),
    ),
  );
}
