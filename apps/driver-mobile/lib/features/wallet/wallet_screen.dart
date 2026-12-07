import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_sizes.dart';
import '../../core/errors/error_handler.dart';
import '../../core/network/supabase_client.dart';
import '../../core/theme/text_styles.dart';
import '../../core/widgets/buttons/primary_button.dart';
import '../../core/widgets/cards/info_card.dart';
import '../../core/widgets/feedback/app_snackbar.dart';

String _money(String currency, num amount) =>
    '$currency ${NumberFormat('#,##0').format(amount)}';

/// A random key so a retried top-up request is not charged twice.
String newIdempotencyKey() {
  final random = Random.secure();
  return List<String>.generate(
    24,
    (_) => random.nextInt(16).toRadixString(16),
  ).join();
}

class WalletSnapshot {
  const WalletSnapshot({
    required this.currency,
    required this.balance,
    required this.isFrozen,
    required this.transactions,
  });

  final String currency;
  final num balance;
  final bool isFrozen;
  final List<WalletEntry> transactions;
}

class WalletEntry {
  const WalletEntry({
    required this.type,
    required this.amount,
    required this.description,
    required this.createdAt,
  });

  final String type;
  final num amount;
  final String? description;
  final DateTime? createdAt;
}

final walletProvider = FutureProvider.autoDispose<WalletSnapshot>((ref) async {
  final client = ref.read(supabaseProvider);
  final summary = await client.rpc('my_wallet_summary');
  final row = summary is List && summary.isNotEmpty
      ? (summary.first as Map).cast<String, dynamic>()
      : <String, dynamic>{};
  final currency = '${row['currency_code'] ?? 'TZS'}';

  final rows = await client
      .from('wallet_transactions')
      .select(
        'transaction_type, amount, description, created_at, wallets!inner(profile_id)',
      )
      .eq('wallets.profile_id', client.auth.currentUser?.id ?? '')
      .order('created_at', ascending: false)
      .limit(30);

  return WalletSnapshot(
    currency: currency,
    balance: (row['balance'] as num?) ?? 0,
    isFrozen: row['is_frozen'] == true,
    transactions: [
      for (final item in rows)
        WalletEntry(
          type: '${item['transaction_type']}',
          amount: (item['amount'] as num?) ?? 0,
          description: item['description'] as String?,
          createdAt: DateTime.tryParse('${item['created_at'] ?? ''}'),
        ),
    ],
  );
});

/// Pushed route: the driver's wallet. Commission on cash fares is taken from
/// it, so a driver who collects cash keeps it topped up through mobile money.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(walletProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Wallet', 'Pochi'))),
      body: wallet.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSizes.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ErrorHandler.map(error, stackTrace: stack).message,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSizes.md),
                PrimaryButton(
                  label: tr('Try again', 'Jaribu tena'),
                  onPressed: () => ref.invalidate(walletProvider),
                ),
              ],
            ),
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(walletProvider),
          child: ListView(
            padding: const EdgeInsets.all(AppSizes.lg),
            children: [
              InfoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Wallet balance', 'Salio la pochi'),
                      style: TextStyles.caption.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _money(data.currency, data.balance),
                      style: TextStyles.display.copyWith(
                        fontSize: 32,
                        color: data.balance < 0 ? context.colors.error : null,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      data.balance < 0
                          ? tr(
                              'You owe commission on cash trips. Top up to clear it.',
                              'Unadaiwa kamisheni ya safari za pesa taslimu. Ongeza salio kulipa.',
                            )
                          : tr(
                              'Commission on trips paid in cash is taken from this balance.',
                              'Kamisheni ya safari zilizolipwa kwa pesa taslimu hukatwa kutoka salio hili.',
                            ),
                      style: TextStyles.body.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    if (data.isFrozen) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          'This wallet is frozen. Contact support.',
                          'Pochi hii imesimamishwa. Wasiliana na msaada.',
                        ),
                        style: TextStyles.body.copyWith(
                          color: context.colors.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSizes.md),
              PrimaryButton(
                label: tr(
                  'Top up with mobile money',
                  'Ongeza salio kwa pesa ya simu',
                ),
                icon: Icons.add_card_rounded,
                onPressed: () async {
                  final done = await showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => TopUpSheet(currency: data.currency),
                  );
                  if (done == true) ref.invalidate(walletProvider);
                },
              ),
              const SizedBox(height: AppSizes.lg),
              Text(
                tr('Recent activity', 'Shughuli za karibuni'),
                style: TextStyles.title,
              ),
              const SizedBox(height: AppSizes.sm),
              if (data.transactions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSizes.lg),
                  child: Text(
                    tr(
                      'No wallet activity yet.',
                      'Bado hakuna shughuli kwenye pochi.',
                    ),
                    style: TextStyles.body.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final entry in data.transactions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    entry.amount >= 0
                        ? Icons.south_west_rounded
                        : Icons.north_east_rounded,
                    color: entry.amount >= 0
                        ? context.colors.secondary
                        : context.colors.error,
                  ),
                  title: Text(entry.description ?? _label(entry.type)),
                  subtitle: entry.createdAt == null
                      ? null
                      : Text(
                          DateFormat('d MMM, h:mm a')
                              .format(entry.createdAt!.toLocal()),
                        ),
                  trailing: Text(
                    '${entry.amount >= 0 ? '+' : ''}${_money(data.currency, entry.amount)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _label(String type) => switch (type) {
    'topup' => tr('Top-up', 'Kuongeza salio'),
    'commission_deduction' => tr('Commission', 'Kamisheni'),
    'driver_earning' => tr('Trip earning', 'Mapato ya safari'),
    'payout' => tr('Payout', 'Malipo kwako'),
    _ => type.replaceAll('_', ' '),
  };
}

/// Amount + phone, then a USSD prompt on the phone; polls until it settles.
class TopUpSheet extends ConsumerStatefulWidget {
  const TopUpSheet({super.key, required this.currency, this.fleetId});

  final String currency;
  final String? fleetId;

  @override
  ConsumerState<TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends ConsumerState<TopUpSheet> {
  final _amount = TextEditingController();
  final _phone = TextEditingController();
  final _key = newIdempotencyKey();
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    final phone = ref.read(supabaseProvider).auth.currentUser?.phone;
    if (phone != null && phone.isNotEmpty) _phone.text = phone;
  }

  @override
  void dispose() {
    _amount.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final phone = _phone.text.replaceAll(RegExp(r'[\s-]'), '');
    if (amount == null || amount < 1000) {
      AppSnackbar.showError(
        context,
        tr('Enter at least 1,000.', 'Weka angalau 1,000.'),
      );
      return;
    }
    if (!RegExp(r'^\+?[0-9]{9,15}$').hasMatch(phone)) {
      AppSnackbar.showError(
        context,
        tr(
          'Enter your mobile money number.',
          'Weka namba yako ya pesa ya simu.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _status = tr('Sending the request…', 'Inatuma ombi…');
    });
    final client = ref.read(supabaseProvider);
    try {
      final response = await client.functions.invoke(
        'wallet-topup-initiate',
        headers: {'X-Idempotency-Key': _key},
        body: {
          'amount': amount,
          'phone': phone,
          if (widget.fleetId != null) 'fleet_id': widget.fleetId,
        },
      );
      final data =
          (response.data is Map ? response.data['data'] : null) as Map?;
      final topupId = data?['topup_id'] as String?;
      if (topupId == null) throw StateError('The top-up could not be started.');
      setState(
        () => _status = tr(
          'Approve the payment on your phone…',
          'Idhinisha malipo kwenye simu yako…',
        ),
      );
      final result = await _waitFor(client, topupId);
      if (!mounted) return;
      if (result == 'succeeded') {
        AppSnackbar.showSuccess(
          context,
          tr('Wallet topped up.', 'Salio la pochi limeongezwa.'),
        );
        Navigator.of(context).pop(true);
      } else if (result == 'pending') {
        AppSnackbar.showInfo(
          context,
          tr(
            'Still waiting for the payment. Your balance updates once it is confirmed.',
            'Bado tunasubiri malipo. Salio lako litasasishwa yakithibitishwa.',
          ),
        );
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _busy = false;
          _status = tr(
            'The payment did not go through ($result). Try again.',
            'Malipo hayakufanikiwa ($result). Jaribu tena.',
          );
        });
      }
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
      });
      AppSnackbar.showError(
        context,
        ErrorHandler.map(error, stackTrace: stack).message,
      );
    }
  }

  /// Polls for up to two minutes; the webhook usually lands well before.
  Future<String> _waitFor(SupabaseClient client, String topupId) async {
    for (var i = 0; i < 24; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted) return 'pending';
      try {
        final response = await client.functions.invoke(
          'wallet-topup-status',
          body: {'topup_id': topupId},
        );
        final data =
            (response.data is Map ? response.data['data'] : null) as Map?;
        final status = '${data?['status'] ?? 'pending'}';
        if (status != 'pending') return status;
      } catch (_) {
        // Keep waiting: a transient error must not abandon a paid top-up.
      }
    }
    return 'pending';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSizes.lg,
        AppSizes.lg,
        AppSizes.lg,
        MediaQuery.of(context).viewInsets.bottom + AppSizes.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Top up wallet', 'Ongeza salio la pochi'),
            style: TextStyles.title,
          ),
          const SizedBox(height: AppSizes.md),
          TextField(
            controller: _amount,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr(
                'Amount (${widget.currency})',
                'Kiasi (${widget.currency})',
              ),
              hintText: '10000',
            ),
          ),
          const SizedBox(height: AppSizes.sm),
          TextField(
            controller: _phone,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: tr('Mobile money number', 'Namba ya pesa ya simu'),
              hintText: '255712345678',
            ),
          ),
          if (_status != null) ...[
            const SizedBox(height: AppSizes.md),
            Text(_status!, style: TextStyles.body),
          ],
          const SizedBox(height: AppSizes.md),
          PrimaryButton(
            label: tr('Top up', 'Ongeza salio'),
            isLoading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Shown on a delivered trip that is still unpaid: the driver confirms the
/// customer paid cash, and the commission is taken from the wallet.
class CashPaymentCard extends ConsumerStatefulWidget {
  const CashPaymentCard({super.key, required this.jobId});

  final String jobId;

  @override
  ConsumerState<CashPaymentCard> createState() => _CashPaymentCardState();
}

class _CashPaymentCardState extends ConsumerState<CashPaymentCard> {
  late Future<Map<String, dynamic>?> _job = _load();
  bool _busy = false;

  Future<Map<String, dynamic>?> _load() async {
    final row = await ref
        .read(supabaseProvider)
        .from('jobs')
        .select('payment_status, payment_method')
        .eq('id', widget.jobId)
        .maybeSingle();
    return row;
  }

  Future<void> _record() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Customer paid cash?', 'Mteja amelipa pesa taslimu?')),
        content: Text(
          tr(
            'Only confirm once you have the full fare in hand. SafeShift\'s commission will be taken from your wallet.',
            'Thibitisha tu ukiwa umepokea nauli yote mkononi. Kamisheni ya SafeShift itakatwa kutoka pochi yako.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Ghairi')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Yes, I have the cash', 'Ndiyo, nimepokea pesa')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(supabaseProvider)
          .rpc('job_record_cash_payment', params: {'p_job_id': widget.jobId});
      if (!mounted) return;
      AppSnackbar.showSuccess(
        context,
        tr('Cash payment recorded.', 'Malipo ya pesa taslimu yamerekodiwa.'),
      );
      ref.invalidate(walletProvider);
      setState(() {
        _busy = false;
        _job = _load();
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.showError(
        context,
        ErrorHandler.map(error, stackTrace: stack).message,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _job,
      builder: (context, snapshot) {
        final job = snapshot.data;
        if (job == null) return const SizedBox.shrink();
        final paid = job['payment_status'] == 'paid';
        if (paid && job['payment_method'] != 'cash') {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: AppSizes.md),
          child: InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Payment', 'Malipo'), style: TextStyles.title),
                const SizedBox(height: AppSizes.sm),
                Text(
                  paid
                      ? tr(
                          'Paid in cash. Commission was taken from your wallet.',
                          'Imelipwa kwa pesa taslimu. Kamisheni imekatwa kutoka pochi yako.',
                        )
                      : tr(
                          'Not paid yet. If the customer paid you in cash, record it here.',
                          'Bado haijalipwa. Kama mteja amekulipa pesa taslimu, irekodi hapa.',
                        ),
                  style: TextStyles.body.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                if (!paid) ...[
                  const SizedBox(height: AppSizes.md),
                  PrimaryButton(
                    label: tr(
                      'Customer paid cash',
                      'Mteja amelipa pesa taslimu',
                    ),
                    icon: Icons.payments_rounded,
                    isLoading: _busy,
                    onPressed: _busy ? null : _record,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
