import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../constants/app_colors.dart';
import '../../constants/app_sizes.dart';
import '../../theme/text_styles.dart';
import '../../../shared/payments/payment_methods.dart';
import '../../../features/booking/domain/entities/job.dart';

String formatTzs(num amount) => 'TZS ${NumberFormat('#,##0').format(amount)}';

class ReceiptCard extends StatelessWidget {
  const ReceiptCard({
    super.key,
    required this.jobId,
    required this.date,
    required this.driverName,
    required this.pickup,
    required this.destination,
    required this.total,
    required this.paymentMethod,
  });

  factory ReceiptCard.fromJob({
    Key? key,
    required Job job,
    required String driverName,
  }) => ReceiptCard(
    key: key,
    jobId: job.id,
    date: job.createdAt ?? DateTime.now(),
    driverName: driverName,
    pickup: job.pickupAddress,
    destination: job.destinationAddress,
    total: job.quoteAmount,
    paymentMethod: paymentMethodLabel(job.paymentMethod),
  );

  final String jobId;
  final DateTime date;
  final String driverName;
  final String pickup;
  final String destination;
  final num total;
  final String paymentMethod;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSizes.md),
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.colors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.receipt_long_rounded, color: context.colors.primary),
            const SizedBox(width: AppSizes.sm),
            Text(
              tr('Trip receipt', 'Risiti ya safari'),
              style: TextStyles.title,
            ),
          ],
        ),
        const SizedBox(height: AppSizes.md),
        _ReceiptRow(label: tr('Job ID', 'Namba ya kazi'), value: jobId),
        _ReceiptRow(
          label: tr('Date', 'Tarehe'),
          value: DateFormat('d MMM yyyy, h:mm a').format(date),
        ),
        _ReceiptRow(label: tr('Driver', 'Dereva'), value: driverName),
        const Divider(height: AppSizes.lg),
        _ReceiptRow(label: tr('Pickup', 'Kuchukua'), value: pickup),
        _ReceiptRow(label: tr('Destination', 'Unakoenda'), value: destination),
        _ReceiptRow(label: tr('Payment', 'Malipo'), value: paymentMethod),
        const Divider(height: AppSizes.lg),
        _ReceiptRow(
          label: tr('Total paid', 'Jumla iliyolipwa'),
          value: formatTzs(total),
          isTotal: true,
        ),
      ],
    ),
  );
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.isTotal = false,
  });
  final String label;
  final String value;
  final bool isTotal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: TextStyles.caption.copyWith(
              color: context.colors.onSurfaceVariant,
              fontSize: isTotal ? 14 : 12,
            ),
          ),
        ),
        const SizedBox(width: AppSizes.md),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: isTotal
                ? TextStyles.title.copyWith(color: context.colors.onSurface)
                : const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
