import 'package:supabase_flutter/supabase_flutter.dart';

/// A promotion the signed-in customer can currently discover.
///
/// The backend filters customer-specific rules before returning this list.
/// Vehicle, route, and minimum-fare rules are still checked when a quote is
/// calculated, so this is never treated as a final discount promise.
class PromoOffer {
  const PromoOffer({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.discountType,
    required this.discountValue,
    required this.maxDiscountAmount,
    required this.minPurchaseAmount,
    required this.currencyCode,
    required this.validTo,
    required this.requiresQuoteCheck,
  });

  final String id;
  final String code;
  final String name;
  final String? description;
  final String discountType;
  final double discountValue;
  final double? maxDiscountAmount;
  final double minPurchaseAmount;
  final String? currencyCode;
  final DateTime? validTo;
  final bool requiresQuoteCheck;

  factory PromoOffer.fromMap(Map<String, dynamic> row) => PromoOffer(
    id: row['id'] as String,
    code: row['code'] as String,
    name: row['name'] as String,
    description: row['description'] as String?,
    discountType: row['discount_type'] as String? ?? 'percentage',
    discountValue: (row['discount_value'] as num?)?.toDouble() ?? 0,
    maxDiscountAmount: (row['max_discount_amount'] as num?)?.toDouble(),
    minPurchaseAmount: (row['min_purchase_amount'] as num?)?.toDouble() ?? 0,
    currencyCode: (row['currency_code'] as String?)?.trim(),
    validTo: DateTime.tryParse('${row['valid_to'] ?? ''}'),
    requiresQuoteCheck: row['requires_quote_check'] == true,
  );
}

class PromoRepository {
  PromoRepository(this._client);

  final SupabaseClient _client;

  Future<List<PromoOffer>> availablePromos() async {
    final rows = await _client.rpc('customer_available_promos');
    if (rows is! List) return const <PromoOffer>[];
    return rows
        .whereType<Map>()
        .map((row) => PromoOffer.fromMap(row.cast<String, dynamic>()))
        .toList(growable: false);
  }
}
