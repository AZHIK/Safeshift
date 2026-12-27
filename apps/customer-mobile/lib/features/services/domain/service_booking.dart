import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

/// The SafeShift services a booking can belong to. Mirrors the
/// `public.service_type` enum (0219_service_types.sql), minus `general`.
enum SafeShiftService {
  kuhama('kuhama'),
  afterShopping('after_shopping'),
  tumaMkoani('tuma_mkoani'),
  pokeaMkoani('pokea_mkoani'),
  delivery('delivery');

  const SafeShiftService(this.apiValue);

  /// The value the quote-calculate function and the database use.
  final String apiValue;

  static SafeShiftService? fromApi(String? value) {
    for (final service in values) {
      if (service.apiValue == value) return service;
    }
    return null;
  }

  String get label => switch (this) {
    kuhama => tr('Moving', 'Kuhama'),
    afterShopping => tr('After shopping', 'Mzigo wa sokoni'),
    tumaMkoani => tr('Send upcountry', 'Tuma mkoani'),
    pokeaMkoani => tr('Receive from upcountry', 'Pokea kutoka mkoani'),
    delivery => tr('Delivery', 'Delivery'),
  };

  IconData get icon => switch (this) {
    kuhama => Icons.chair_rounded,
    afterShopping => Icons.shopping_bag_rounded,
    tumaMkoani => Icons.directions_bus_rounded,
    pokeaMkoani => Icons.move_to_inbox_rounded,
    delivery => Icons.local_shipping_rounded,
  };
}

/// Move size choices; keys match the quote-calculate validation.
const houseSizes = ['room', 'one_bedroom', 'two_bedroom', 'three_plus'];
const officeSizes = ['small_office', 'large_office'];

const moveSizes = <String, (String, String)>{
  'room': ('Single room', 'Chumba kimoja'),
  'one_bedroom': ('Room and sitting room', 'Chumba na sebule'),
  'two_bedroom': ('2 bedrooms', 'Vyumba 2'),
  'three_plus': ('3+ bedrooms', 'Vyumba 3+'),
  'small_office': ('Small office', 'Ofisi ndogo'),
  'large_office': ('Large office', 'Ofisi kubwa'),
};

String moveSizeLabel(String key) {
  final names = moveSizes[key];
  return names == null ? key : tr(names.$1, names.$2);
}

/// Matches service_catalog.min_lead_minutes for kuhama (0221).
const kMoveLeadTime = Duration(hours: 2);

String normalisePhone(String raw) => raw.replaceAll(RegExp(r'[\s()-]'), '');

bool isValidPhone(String raw) =>
    RegExp(r'^\+?[0-9]{9,15}$').hasMatch(normalisePhone(raw));

/// A chosen service plus the few details the home sheet collects for it.
/// The details are sent as `service_details` with every quote and copied to
/// the job.
@immutable
class ServiceBooking {
  const ServiceBooking({required this.service, this.details = const {}});

  final SafeShiftService service;
  final Map<String, Object> details;

  /// [details] as sent to quote-calculate, which rejects unknown keys.
  Map<String, Object> get apiDetails => Map.of(details);

  ServiceBooking withDetail(String key, Object? value) {
    final next = Map<String, Object>.of(details);
    if (value == null || (value is String && value.trim().isEmpty)) {
      next.remove(key);
    } else {
      next[key] = value is String ? value.trim() : value;
    }
    return ServiceBooking(service: service, details: next);
  }

  String? _text(String key) {
    final value = details[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  /// What the customer still has to fill in before the move can be priced,
  /// or null when the booking is complete. [scheduledAt] is the ride's
  /// pickup time, which is the "when" of a move.
  String? missing({DateTime? scheduledAt, DateTime? now}) {
    switch (service) {
      case SafeShiftService.kuhama:
        if (_text('move_size') == null) {
          return details['move_kind'] == 'office'
              ? tr('Choose the office size.', 'Chagua ukubwa wa ofisi.')
              : tr('Choose the house size.', 'Chagua ukubwa wa nyumba.');
        }
        if (scheduledAt == null) {
          return tr('Choose when you are moving.', 'Chagua lini unahama.');
        }
        if (!scheduledAt.isAfter((now ?? DateTime.now()).add(kMoveLeadTime))) {
          return tr(
            'Book a move at least 2 hours ahead.',
            'Panga kuhama angalau saa 2 kabla.',
          );
        }
        return null;
      case SafeShiftService.afterShopping:
        return null;
      case SafeShiftService.tumaMkoani:
        if (_text('bus_operator') == null ||
            _text('destination_town') == null ||
            _text('receiving_station') == null) {
          return tr(
            'Enter the bus company, the region and the station where it is collected.',
            'Jaza kampuni ya basi, mkoa na kituo cha kupokelea mzigo.',
          );
        }
        if (!isValidPhone(_text('receiver_phone') ?? '')) {
          return tr(
            "Enter the receiver's phone number.",
            'Jaza namba ya simu ya mpokeaji.',
          );
        }
        return null;
      case SafeShiftService.pokeaMkoani:
        if (_text('bus_operator') == null || _text('waybill_number') == null) {
          return tr(
            'Enter the bus company and the receipt number.',
            'Jaza kampuni ya basi na namba ya risiti.',
          );
        }
        return null;
      case SafeShiftService.delivery:
        if (_text('recipient_name') == null ||
            !isValidPhone(_text('recipient_phone') ?? '')) {
          return tr(
            "Enter the customer's name and phone number.",
            'Jaza jina na namba ya simu ya mteja.',
          );
        }
        return null;
    }
  }
}
