import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

import '../l10n/shared_strings.dart';

/// Which catalogue ran out of rows.
enum CatalogKind {
  /// `public.vehicle_types` — the sizes a customer can book.
  vehicles,

  /// `public.cargo_types` — what a customer says they are moving.
  cargo,
}

/// Shown when the catalogue has no active rows for the user's country.
///
/// The catalogues live in the database and the apps carry no built-in list,
/// so an empty catalogue means an empty screen — with an explanation rather
/// than a blank one.
class CatalogEmptyNotice extends StatelessWidget {
  const CatalogEmptyNotice({
    super.key,
    required this.kind,
    this.message,
    this.icon,
  });

  final CatalogKind kind;

  /// Overrides the default wording.
  final String? message;

  final IconData? icon;

  String _title(SharedStrings s) => switch (kind) {
    CatalogKind.vehicles => s.noVehiclesTitle,
    CatalogKind.cargo => s.noCargoTitle,
  };

  String _message(SharedStrings s) => switch (kind) {
    CatalogKind.vehicles => s.noVehiclesBody,
    CatalogKind.cargo => s.noCargoBody,
  };

  IconData get _icon => switch (kind) {
    CatalogKind.vehicles => Icons.local_shipping_outlined,
    CatalogKind.cargo => Icons.inventory_2_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                icon ?? _icon,
                size: 20,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _title(SharedStrings.of(context)),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: context.colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message ?? _message(SharedStrings.of(context)),
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
