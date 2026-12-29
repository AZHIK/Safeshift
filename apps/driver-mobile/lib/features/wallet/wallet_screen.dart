import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:safeshift_shared/safeshift_shared.dart'
    show checkMobileMoneyPhone, tr;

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

/// A random key so a retried top-up or withdrawal is not processed twice.
String newIdempotencyKey() {
  final random = Random.secure();
  return List<String>.generate(
    24,
    (_) => random.nextInt(16).toRadixString(16),
  ).join();
}

/// Whether the server gave a final answer to a request. If it did, a retry
/// is a new request and needs a new key; if the reply was lost, the same key
/// makes the retry safe.
bool _serverAnswered(Object error) =>
    error is FunctionException &&
    error.details is Map &&
    (error.details as Map)['error'] is Map;

/// The least that can be withdrawn: the payout provider's own minimum.
const minimumWithdrawal = 5000;

class WalletSnapshot {
  const WalletSnapshot({
    required this.currency,
    required this.balance,
    required this.isFrozen,
    required this.transactions,
    this.withdrawable = 0,
    this.withdrawalInProgress = false,
    this.canWithdraw = false,
  });

  final String currency;
  final num balance;
  final bool isFrozen;
  final List<WalletEntry> transactions;

  /// What can be withdrawn now: the balance less payouts already queued.
  final num withdrawable;
  final bool withdrawalInProgress;

  /// False for fleet drivers (the fleet owner withdraws) and suspended or
  /// frozen accounts.
  final bool canWithdraw;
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
    withdrawable: (row['withdrawable'] as num?) ?? 0,
    withdrawalInProgress: row['withdrawal_in_progress'] == true,
    canWithdraw: row['can_withdraw'] == true,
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

/// Pushed route: the driver's wallet. Trip earnings paid electronically land
/// here and can be withdrawn to mobile money; commission on cash fares is
/// taken from it, so a driver who collects cash keeps it topped up.
class WalletScreen extends ConsumerStatefulWidget {
  const WalletScreen({super.key, this.openWithdraw = false});

  /// Opens the withdraw sheet once the wallet has loaded (from Cash out).
  final bool openWithdraw;

  @override
  ConsumerState<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends ConsumerState<WalletScreen> {
  bool _autoOpened = false;

  Future<void> _topUp(WalletSnapshot data) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Closed with its button, so a request in progress is never lost to a
      // stray tap or swipe.
      isDismissible: false,
      enableDrag: false,
      builder: (_) => TopUpSheet(currency: data.currency),
    );
    if (mounted) ref.invalidate(walletProvider);
  }

  Future<void> _withdraw(WalletSnapshot data) async {
    if (!data.canWithdraw) {
      AppSnackbar.showInfo(
        context,
        data.isFrozen
            ? tr(
                'This wallet is frozen. Contact support.',
                'Pochi hii imesimamishwa. Wasiliana na msaada.',
              )
            : tr(
                'Your fleet owner withdraws earnings for fleet trips.',
                'Mmiliki wa kampuni yako ndiye hutoa mapato ya safari za kampuni.',
              ),
      );
      return;
    }
    if (data.withdrawalInProgress) {
      AppSnackbar.showInfo(
        context,
        tr(
          'A withdrawal is already on its way.',
          'Kuna pesa unazotoa ambazo bado ziko njiani.',
        ),
      );
      return;
    }
    if (data.withdrawable < minimumWithdrawal) {
      AppSnackbar.showInfo(
        context,
        tr(
          'You need at least ${_money(data.currency, minimumWithdrawal)} to withdraw.',
          'Unahitaji angalau ${_money(data.currency, minimumWithdrawal)} kutoa pesa.',
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Closed with its button, so a request in progress is never lost to a
      // stray tap or swipe.
      isDismissible: false,
      enableDrag: false,
      builder: (_) =>
          WithdrawSheet(currency: data.currency, available: data.withdrawable),
    );
    if (mounted) ref.invalidate(walletProvider);
  }

  @override
  Widget build(BuildContext context) {
    final wallet = ref.watch(walletProvider);
    final loaded = wallet.asData?.value;
    if (widget.openWithdraw && !_autoOpened && loaded != null) {
      _autoOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _withdraw(loaded);
      });
    }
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
                    if (data.balance < 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          'You owe commission on cash trips. Top up to clear it.',
                          'Unadaiwa kamisheni ya safari za pesa taslimu. Ongeza salio kulipa.',
                        ),
                        style: TextStyles.body.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ] else if (data.canWithdraw &&
                        data.withdrawable != data.balance) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          'Available to withdraw: ${_money(data.currency, data.withdrawable)}',
                          'Unaweza kutoa: ${_money(data.currency, data.withdrawable)}',
                        ),
                        style: TextStyles.body.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (data.withdrawalInProgress) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          'A withdrawal is on its way to your phone.',
                          'Pesa unazotoa ziko njiani kwenda kwenye simu yako.',
                        ),
                        style: TextStyles.body.copyWith(
                          color: context.colors.primary,
                        ),
                      ),
                    ],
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
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      label: tr('Deposit', 'Weka pesa'),
                      icon: Icons.south_west_rounded,
                      onPressed: () => _topUp(data),
                    ),
                  ),
                  const SizedBox(width: AppSizes.sm),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        onPressed: data.isFrozen ? null : () => _withdraw(data),
                        icon: const Icon(Icons.north_east_rounded),
                        label: Text(tr('Withdraw', 'Toa pesa')),
                      ),
                    ),
                  ),
                ],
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
    'topup' => tr('Deposit', 'Kuweka pesa'),
    'commission_deduction' => tr('Commission', 'Kamisheni'),
    'driver_earning' => tr('Trip earning', 'Mapato ya safari'),
    'payout' => tr('Withdrawal', 'Kutoa pesa'),
    'adjustment' => tr('Adjustment', 'Marekebisho'),
    'withholding_tax' => tr('Withholding tax', 'Kodi ya zuio'),
    _ => type.replaceAll('_', ' '),
  };
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: TextStyles.title)),
      IconButton(
        onPressed: onClose,
        tooltip: tr('Close', 'Funga'),
        icon: const Icon(Icons.close_rounded),
      ),
    ],
  );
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
  String _key = newIdempotencyKey();
  bool _busy = false;
  String? _status;

  /// Shown inside the sheet: a snackbar would be hidden behind it.
  String? _error;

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
    final checked = checkMobileMoneyPhone(_phone.text);
    if (amount == null || amount < 1000) {
      setState(
        () => _error = tr('Enter at least 1,000.', 'Weka angalau 1,000.'),
      );
      return;
    }
    final phone = checked.phone;
    if (phone == null) {
      setState(() => _error = checked.error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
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
      if (!mounted) return;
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
        Navigator.of(context).pop();
      } else if (result == 'pending') {
        AppSnackbar.showInfo(
          context,
          tr(
            'Still waiting for the payment. Your balance updates once it is confirmed.',
            'Bado tunasubiri malipo. Salio lako litasasishwa yakithibitishwa.',
          ),
        );
        Navigator.of(context).pop();
      } else {
        setState(() {
          _busy = false;
          _key = newIdempotencyKey();
          _status = null;
          _error = tr(
            result == 'cancelled'
                ? 'The payment was cancelled or not approved in time. Try again.'
                : 'The payment did not go through. Check your balance and try again.',
            result == 'cancelled'
                ? 'Malipo yameghairiwa au hayakuthibitishwa kwa wakati. Jaribu tena.'
                : 'Malipo hayakufanikiwa. Angalia salio lako kisha ujaribu tena.',
          );
        });
      }
    } catch (error, stack) {
      if (!mounted) return;
      final message = ErrorHandler.map(error, stackTrace: stack).message;
      setState(() {
        _busy = false;
        _status = null;
        _error = message;
        if (_serverAnswered(error)) _key = newIdempotencyKey();
      });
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

  void _close() {
    if (_busy) {
      AppSnackbar.showInfo(
        context,
        tr(
          'Your request continues. The wallet updates once it is confirmed.',
          'Ombi lako linaendelea. Pochi itasasishwa likithibitishwa.',
        ),
      );
    }
    Navigator.of(context).pop();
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
          _SheetHeader(
            title: tr('Deposit to wallet', 'Weka pesa kwenye pochi'),
            onClose: _close,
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
          if (_error != null) ...[
            const SizedBox(height: AppSizes.md),
            Text(
              _error!,
              style: TextStyles.body.copyWith(color: context.colors.error),
            ),
          ],
          const SizedBox(height: AppSizes.md),
          PrimaryButton(
            label: tr('Deposit', 'Weka pesa'),
            isLoading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Amount + mobile-money number; the money is sent from the wallet and the
/// sheet polls until the provider confirms (or returns) it.
class WithdrawSheet extends ConsumerStatefulWidget {
  const WithdrawSheet({
    super.key,
    required this.currency,
    required this.available,
    this.fleetId,
  });

  final String currency;
  final num available;
  final String? fleetId;

  @override
  ConsumerState<WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends ConsumerState<WithdrawSheet> {
  static const _maximum = 5000000;

  final _amount = TextEditingController();
  final _phone = TextEditingController();
  String _key = newIdempotencyKey();
  bool _busy = false;
  String? _status;

  /// Shown inside the sheet: a snackbar would be hidden behind it.
  String? _error;

  int get _max => min(widget.available.floor(), _maximum);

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
    final checked = checkMobileMoneyPhone(_phone.text);
    if (amount == null || amount < minimumWithdrawal) {
      setState(
        () => _error = tr('Enter at least 5,000.', 'Weka angalau 5,000.'),
      );
      return;
    }
    if (amount > _max) {
      setState(
        () => _error = tr(
          'You can withdraw up to ${_money(widget.currency, _max)}.',
          'Unaweza kutoa hadi ${_money(widget.currency, _max)}.',
        ),
      );
      return;
    }
    final phone = checked.phone;
    if (phone == null) {
      setState(() => _error = checked.error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = tr('Sending…', 'Inatuma…');
    });
    final client = ref.read(supabaseProvider);
    try {
      final response = await client.functions.invoke(
        'wallet-withdraw-initiate',
        headers: {'X-Idempotency-Key': _key},
        body: {
          'amount': amount,
          'phone': phone,
          if (widget.fleetId != null) 'fleet_id': widget.fleetId,
        },
      );
      final data =
          (response.data is Map ? response.data['data'] : null) as Map?;
      final id = data?['withdrawal_id'] as String?;
      if (id == null) throw StateError('The withdrawal could not be started.');
      if (!mounted) return;
      var status = '${data?['status'] ?? 'pending'}';
      if (status == 'pending' || status == 'processing') {
        setState(
          () => _status = tr(
            'Sending ${_money(widget.currency, amount)} to $phone…',
            'Inatuma ${_money(widget.currency, amount)} kwenda $phone…',
          ),
        );
        status = await _waitFor(client, id);
      }
      if (!mounted) return;
      if (status == 'succeeded') {
        AppSnackbar.showSuccess(
          context,
          tr(
            '${_money(widget.currency, amount)} sent to $phone.',
            '${_money(widget.currency, amount)} imetumwa kwenda $phone.',
          ),
        );
        Navigator.of(context).pop();
      } else if (status == 'pending' || status == 'processing') {
        AppSnackbar.showInfo(
          context,
          tr(
            'Your withdrawal is on its way. It can take a few minutes.',
            'Pesa zako ziko njiani. Inaweza kuchukua dakika chache.',
          ),
        );
        Navigator.of(context).pop();
      } else {
        // Failed or cancelled: the server has already returned the money.
        ref.invalidate(walletProvider);
        setState(() {
          _busy = false;
          _key = newIdempotencyKey();
          _status = null;
          _error = tr(
            'The withdrawal did not go through. The money is back in your wallet.',
            'Kutoa pesa hakukufanikiwa. Pesa zimerudi kwenye pochi yako.',
          );
        });
      }
    } catch (error, stack) {
      if (!mounted) return;
      final message = ErrorHandler.map(error, stackTrace: stack).message;
      setState(() {
        _busy = false;
        _status = null;
        _error = message;
        if (_serverAnswered(error)) _key = newIdempotencyKey();
      });
    }
  }

  /// Polls for up to a minute; slow transfers finish in the background.
  Future<String> _waitFor(SupabaseClient client, String id) async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted) return 'processing';
      try {
        final response = await client.functions.invoke(
          'wallet-withdraw-status',
          body: {'withdrawal_id': id},
        );
        final data =
            (response.data is Map ? response.data['data'] : null) as Map?;
        final status = '${data?['status'] ?? 'processing'}';
        if (status != 'pending' && status != 'processing') return status;
      } catch (_) {
        // Keep waiting: the transfer carries on regardless.
      }
    }
    return 'processing';
  }

  void _close() {
    if (_busy) {
      AppSnackbar.showInfo(
        context,
        tr(
          'Your request continues. The wallet updates once it is confirmed.',
          'Ombi lako linaendelea. Pochi itasasishwa likithibitishwa.',
        ),
      );
    }
    Navigator.of(context).pop();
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
          _SheetHeader(title: tr('Withdraw', 'Toa pesa'), onClose: _close),
          const SizedBox(height: 4),
          Text(
            tr(
              'Available: ${_money(widget.currency, widget.available)}',
              'Unaweza kutoa: ${_money(widget.currency, widget.available)}',
            ),
            style: TextStyles.body.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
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
              suffixIcon: TextButton(
                onPressed: _busy ? null : () => _amount.text = '$_max',
                child: Text(tr('All', 'Zote')),
              ),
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
          if (_error != null) ...[
            const SizedBox(height: AppSizes.md),
            Text(
              _error!,
              style: TextStyles.body.copyWith(color: context.colors.error),
            ),
          ],
          const SizedBox(height: AppSizes.md),
          PrimaryButton(
            label: tr('Withdraw', 'Toa pesa'),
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
