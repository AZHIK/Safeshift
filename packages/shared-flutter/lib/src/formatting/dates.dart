import 'package:intl/intl.dart';

import '../l10n/shared_strings.dart';

/// East Africa Time is UTC+3 year-round (no daylight saving).
const Duration _eastAfricaTimeOffset = Duration(hours: 3);

// Formatters follow the active app language (see safeShiftLanguageCode).
DateFormat get _dateTime =>
    DateFormat('d MMM yyyy, HH:mm', safeShiftLanguageCode);
DateFormat get _dateOnly => DateFormat('d MMM yyyy', safeShiftLanguageCode);
DateFormat get _timeOnly => DateFormat('HH:mm', safeShiftLanguageCode);

/// Converts an instant to Dar es Salaam wall-clock time.
DateTime toDarEsSalaam(DateTime value) =>
    value.toUtc().add(_eastAfricaTimeOffset);

String formatDarEsSalaamDateTime(DateTime value) =>
    _dateTime.format(toDarEsSalaam(value));

String formatDarEsSalaamDate(DateTime value) =>
    _dateOnly.format(toDarEsSalaam(value));

String formatDarEsSalaamTime(DateTime value) =>
    _timeOnly.format(toDarEsSalaam(value));
