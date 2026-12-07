import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;
import 'package:supabase_flutter/supabase_flutter.dart';

/// A vehicle make or model from the catalogue
/// (`public.vehicle_makes` / `public.vehicle_models`).
class CatalogName {
  const CatalogName(this.id, this.name);
  final String id;
  final String name;
}

/// Active makes, by name.
Future<List<CatalogName>> loadVehicleMakes(SupabaseClient client) async {
  final rows = await client
      .from('vehicle_makes')
      .select('id, name')
      .eq('is_active', true)
      .order('name');
  return [
    for (final row in rows)
      CatalogName(row['id'] as String, row['name'] as String),
  ];
}

/// Active models of [makeId], limited to [vehicleTypeId] when the model is
/// tied to a vehicle type.
Future<List<CatalogName>> loadVehicleModels(
  SupabaseClient client,
  String makeId, {
  String? vehicleTypeId,
}) async {
  var query = client
      .from('vehicle_models')
      .select('id, name')
      .eq('make_id', makeId)
      .eq('is_active', true);
  if (vehicleTypeId != null) {
    query = query.or(
      'vehicle_type_id.is.null,vehicle_type_id.eq.$vehicleTypeId',
    );
  }
  final rows = await query.order('name');
  return [
    for (final row in rows)
      CatalogName(row['id'] as String, row['name'] as String),
  ];
}

/// Make and model dropdowns. Both are optional: the model list follows the
/// chosen make, and choosing another make clears the model.
class MakeModelFields extends StatefulWidget {
  const MakeModelFields({
    super.key,
    required this.client,
    required this.makeId,
    required this.modelId,
    required this.onChanged,
    this.vehicleTypeId,
  });

  final SupabaseClient client;
  final String? makeId;
  final String? modelId;
  final String? vehicleTypeId;
  final void Function(String? makeId, String? modelId) onChanged;

  @override
  State<MakeModelFields> createState() => _MakeModelFieldsState();
}

class _MakeModelFieldsState extends State<MakeModelFields> {
  late final Future<List<CatalogName>> _makes = loadVehicleMakes(widget.client);
  Future<List<CatalogName>>? _models;
  String? _modelsFor;

  Future<List<CatalogName>>? _modelsOf(String? makeId) {
    if (makeId == null) return null;
    if (_modelsFor != makeId) {
      _modelsFor = makeId;
      _models = loadVehicleModels(
        widget.client,
        makeId,
        vehicleTypeId: widget.vehicleTypeId,
      );
    }
    return _models;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CatalogName>>(
      future: _makes,
      builder: (context, makesSnap) {
        final makes = makesSnap.data ?? const <CatalogName>[];
        if (makesSnap.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (makesSnap.hasError || makes.isEmpty) {
          return Text(
            tr(
              'No vehicle makes are listed yet. You can add the make and model later from your profile.',
              'Bado hakuna aina za watengenezaji wa magari. Unaweza kuongeza mtengenezaji na modeli baadaye kwenye wasifu wako.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          );
        }
        final makeId = makes.any((m) => m.id == widget.makeId)
            ? widget.makeId
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: makeId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Make (optional)', 'Mtengenezaji (si lazima)'),
              ),
              items: [
                for (final make in makes)
                  DropdownMenuItem(value: make.id, child: Text(make.name)),
              ],
              onChanged: (id) => widget.onChanged(id, null),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<CatalogName>>(
              key: ValueKey(makeId),
              future: _modelsOf(makeId),
              builder: (context, modelsSnap) {
                final models = modelsSnap.data ?? const <CatalogName>[];
                final modelId = models.any((m) => m.id == widget.modelId)
                    ? widget.modelId
                    : null;
                return DropdownButtonFormField<String>(
                  initialValue: modelId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr('Model (optional)', 'Modeli (si lazima)'),
                    helperText:
                        makeId != null &&
                            modelsSnap.connectionState ==
                                ConnectionState.done &&
                            models.isEmpty
                        ? tr(
                            'No models are listed for this make yet.',
                            'Bado hakuna modeli za mtengenezaji huyu.',
                          )
                        : null,
                  ),
                  items: [
                    for (final model in models)
                      DropdownMenuItem(
                        value: model.id,
                        child: Text(model.name),
                      ),
                  ],
                  onChanged: makeId == null
                      ? null
                      : (id) => widget.onChanged(makeId, id),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
