import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/config/mock_mode.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../providers/job_service_provider.dart';

final _tzs = NumberFormat('#,##0');

/// Which part of the trip the card is shown on; changes the instruction.
enum ServiceLeg { offer, pickup, dropoff }

/// The service a job belongs to (Kuhama, Mzigo wa sokoni, Tuma/Pokea
/// mkoani, Delivery), its details and what the driver has to do for it.
/// Shows nothing for plain bookings or in mock mode.
class ServiceDetailsCard extends ConsumerWidget {
  const ServiceDetailsCard({super.key, required this.jobId, required this.leg});

  final String jobId;
  final ServiceLeg leg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mockEnabledProvider)) return const SizedBox.shrink();
    final service = ref.watch(jobServiceProvider(jobId)).value;
    if (service == null) return const SizedBox.shrink();
    final d = service.details;
    String? text(String key) {
      final value = d[key];
      return value is String && value.trim().isNotEmpty ? value : null;
    }

    final (IconData icon, String title) = switch (service.type) {
      'kuhama' => (Icons.chair_rounded, tr('Moving', 'Kuhama')),
      'after_shopping' => (
        Icons.shopping_bag_rounded,
        tr('After shopping', 'Mzigo wa sokoni'),
      ),
      'tuma_mkoani' => (
        Icons.directions_bus_rounded,
        tr('Send upcountry', 'Tuma mkoani'),
      ),
      'pokea_mkoani' => (
        Icons.move_to_inbox_rounded,
        tr('Receive from upcountry', 'Pokea kutoka mkoani'),
      ),
      'delivery' => (Icons.local_shipping_rounded, tr('Delivery', 'Delivery')),
      _ => (Icons.inventory_2_rounded, service.type),
    };

    final lines = <String>[];
    String? instruction;
    switch (service.type) {
      case 'kuhama':
        final kind = d['move_kind'] == 'office'
            ? tr('Office', 'Ofisi')
            : tr('House', 'Nyumba');
        lines.add('$kind · ${_moveSize(text('move_size'))}');
        if (d['helpers'] is int) {
          lines.add(tr('${d['helpers']} helpers', 'Wasaidizi ${d['helpers']}'));
        }
        final from = _access(d['pickup_access']);
        final to = _access(d['dropoff_access']);
        if (from != null) lines.add(tr('From: $from', 'Kutoka: $from'));
        if (to != null) lines.add(tr('To: $to', 'Kwenda: $to'));
        if (d['needs_packing'] == true) {
          lines.add(
            tr('Bring packing materials', 'Beba vifaa vya kufungashia'),
          );
        }
        if (d['needs_assembly'] == true) {
          lines.add(
            tr(
              'Furniture to take apart and rebuild',
              'Samani za kufungua na kufunga',
            ),
          );
        }
        instruction = switch (leg) {
          ServiceLeg.pickup => tr(
            'Count and photograph the items with the customer before loading.',
            'Hesabu na piga picha vitu pamoja na mteja kabla ya kupakia.',
          ),
          ServiceLeg.dropoff => tr(
            'Check every item off with the customer as you unload.',
            'Hakiki kila kitu na mteja unapopakua.',
          ),
          ServiceLeg.offer => null,
        };
      case 'after_shopping':
        if (text('market_name') != null) lines.add(text('market_name')!);
        lines.add(
          d['ride_along'] == true
              ? tr(
                  'Customer travels with the goods',
                  'Mteja anaongozana na mzigo',
                )
              : tr(
                  'Goods only, the shop hands over',
                  'Mzigo peke yake, duka linakabidhi',
                ),
        );
        if (text('shop_contact_phone') != null) {
          lines.add(
            tr(
              'Shop: ${text('shop_contact_phone')}',
              'Duka: ${text('shop_contact_phone')}',
            ),
          );
        }
      case 'tuma_mkoani':
        lines.add(
          [
            text('bus_operator'),
            text('destination_town'),
          ].whereType<String>().join(' → '),
        );
        if (text('receiving_station') != null) {
          lines.add(
            tr(
              'Collected at: ${text('receiving_station')}',
              'Kituo cha kupokelea: ${text('receiving_station')}',
            ),
          );
        }
        final receiver = [
          text('receiver_name'),
          text('receiver_phone'),
        ].whereType<String>().join(' ');
        if (receiver.isNotEmpty) {
          lines.add(
            tr('Receiver upcountry: $receiver', 'Mpokeaji mkoani: $receiver'),
          );
        }
        if (d['freight_payer'] == 'receiver') {
          lines.add(
            tr(
              'Bus fee: paid by the receiver',
              'Nauli ya mzigo: analipa mpokeaji',
            ),
          );
        } else if (d['freight_payer'] == 'customer') {
          lines.add(
            tr(
              'Bus fee: the customer pays the office',
              'Nauli ya mzigo: mteja analipa ofisi',
            ),
          );
        }
        if (leg == ServiceLeg.dropoff) {
          instruction = tr(
            'Hand the parcel to the bus office and take a photo of the bus receipt for the customer.',
            'Kabidhi mzigo ofisi ya basi na piga picha ya risiti kwa ajili ya mteja.',
          );
        }
      case 'pokea_mkoani':
        if (text('bus_operator') != null) lines.add(text('bus_operator')!);
        if (text('waybill_number') != null) {
          lines.add(
            tr(
              'Receipt no. ${text('waybill_number')}',
              'Risiti namba ${text('waybill_number')}',
            ),
          );
        }
        if (text('consignee_name') != null) {
          lines.add(
            tr(
              'Sent to: ${text('consignee_name')}',
              'Imetumwa kwa: ${text('consignee_name')}',
            ),
          );
        }
        final fees = d['office_fees_tzs'];
        if (fees is num && fees > 0) {
          lines.add(
            tr(
              'Office fees: TZS ${_tzs.format(fees)}',
              'Ada ya ofisi: TZS ${_tzs.format(fees)}',
            ),
          );
        }
        if (leg == ServiceLeg.pickup) {
          instruction = tr(
            'Show the receipt number at the parcel desk. Photograph the parcel before you leave the office.',
            'Onyesha namba ya risiti dirishani. Piga picha mzigo kabla ya kuondoka ofisini.',
          );
        }
      case 'delivery':
        if (text('recipient_name') != null) {
          lines.add(
            tr(
              'Customer: ${text('recipient_name')} ${text('recipient_phone') ?? ''}',
              'Mteja: ${text('recipient_name')} ${text('recipient_phone') ?? ''}',
            ),
          );
        }
        if (text('order_reference') != null) {
          lines.add(
            tr(
              'Order ${text('order_reference')}',
              'Oda ${text('order_reference')}',
            ),
          );
        }
        final cod = d['cod_amount_tzs'];
        if (cod is num && cod > 0) {
          lines.add(
            tr(
              'Collect TZS ${_tzs.format(cod)} cash',
              'Pokea TZS ${_tzs.format(cod)} taslimu',
            ),
          );
          if (leg == ServiceLeg.dropoff) {
            instruction = tr(
              'Collect the cash before handing over the order.',
              'Pokea pesa kabla ya kukabidhi oda.',
            );
          }
        }
    }

    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSizes.sm),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSizes.sm),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colors.onPrimaryContainer),
            const SizedBox(width: AppSizes.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  for (final line in lines.where((l) => l.trim().isNotEmpty))
                    Text(
                      line,
                      style: TextStyles.caption.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  if (instruction != null) ...[
                    const SizedBox(height: AppSizes.xs),
                    Text(
                      instruction,
                      style: TextStyles.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _moveSize(String? key) => switch (key) {
  'room' => tr('Single room', 'Chumba kimoja'),
  'one_bedroom' => tr('1 bedroom', 'Chumba 1 na sebule'),
  'two_bedroom' => tr('2 bedrooms', 'Vyumba 2'),
  'three_plus' => tr('3+ bedrooms', 'Vyumba 3 au zaidi'),
  'small_office' => tr('Small office', 'Ofisi ndogo'),
  'large_office' => tr('Large office', 'Ofisi kubwa'),
  _ => key ?? '',
};

String? _access(Object? raw) {
  if (raw is! Map) return null;
  final floor = raw['floor'];
  if (floor is! int || floor == 0) return tr('ground floor', 'chini');
  final lift = raw['has_lift'] == true
      ? tr('lift', 'lifti')
      : tr('stairs', 'ngazi');
  return tr('floor $floor, $lift', 'ghorofa $floor, $lift');
}
