import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../constants/app_colors.dart';
import '../../constants/app_sizes.dart';
import '../../theme/text_styles.dart';
import '../../../shared/mock/mock_locations.dart';

Future<void> showAddressSuggestionSheet({
  required BuildContext context,
  required ValueChanged<MockLocation> onSelected,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => AddressSuggestionSheet(onSelected: onSelected),
);

class AddressSuggestionSheet extends StatefulWidget {
  const AddressSuggestionSheet({super.key, required this.onSelected});
  final ValueChanged<MockLocation> onSelected;

  @override
  State<AddressSuggestionSheet> createState() => _AddressSuggestionSheetState();
}

class _AddressSuggestionSheetState extends State<AddressSuggestionSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = mockLocations
        .where(
          (location) => '${location.name} ${location.district}'
              .toLowerCase()
              .contains(_query.toLowerCase()),
        )
        .toList();
    return SafeArea(
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.78,
        padding: const EdgeInsets.fromLTRB(
          AppSizes.lg,
          AppSizes.md,
          AppSizes.lg,
          AppSizes.md,
        ),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: AppSizes.lg),
            Text(
              tr('Choose a location', 'Chagua mahali'),
              style: TextStyles.title.copyWith(fontSize: 18),
            ),
            const SizedBox(height: AppSizes.md),
            TextField(
              autofocus: true,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: tr(
                  'Search places in Dar es Salaam',
                  'Tafuta maeneo Dar es Salaam',
                ),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: AppSizes.sm),
            Expanded(
              child: ListView.separated(
                itemCount: matches.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final location = matches[index];
                  return Material(
                    color: context.colors.surface,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.location_on_outlined,
                        color: context.colors.primary,
                      ),
                      title: Text(
                        location.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(location.district),
                      onTap: () {
                        widget.onSelected(location);
                        Navigator.pop(context);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
