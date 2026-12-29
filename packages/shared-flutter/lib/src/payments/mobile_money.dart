import '../l10n/shared_strings.dart';
import '../phone/phone_validation.dart';

/// Checks a mobile-money number: any Tanzanian mobile number, on any
/// network. Returns it as 255XXXXXXXXX, or an error to show.
({String? phone, String? error}) checkMobileMoneyPhone(String input) {
  final check = checkPhone(input);
  if (!check.isValid) return (phone: null, error: check.error);
  if (check.isoCode != 'TZ') {
    return (
      phone: null,
      error: tr(
        'Use a Tanzanian mobile number.',
        'Tumia namba ya simu ya Tanzania.',
      ),
    );
  }
  return (phone: check.e164!.replaceFirst('+', ''), error: null);
}

/// Plain-language copy for an error raised by the payment, top-up and
/// withdrawal functions, or null when [raw] is about something else.
String? mobileMoneyErrorMessage(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('no active payment provider') ||
      lower.contains('no active payout provider') ||
      lower.contains('no payment provider is active') ||
      lower.contains('payments are not set up') ||
      lower.contains('no commission rule configured') ||
      lower.contains('snippe api key is not configured')) {
    return tr(
      'Mobile money is not switched on yet. Contact support.',
      'Malipo kwa simu bado hayajawashwa. Wasiliana na msaada.',
    );
  }
  if (lower.contains('withdrawal is already in progress')) {
    return tr(
      'A withdrawal is already on its way. Wait for it to finish.',
      'Kuna pesa unazotoa ambazo bado ziko njiani. Subiri zikamilike.',
    );
  }
  if (lower.contains('insufficient balance')) {
    return tr(
      'Your wallet balance is not enough for that amount.',
      'Salio la pochi yako halitoshi kwa kiasi hicho.',
    );
  }
  if (lower.contains('your fleet owner withdraws')) {
    return tr(
      'Your fleet owner withdraws earnings for fleet trips.',
      'Mmiliki wa kampuni yako ndiye hutoa mapato ya safari za kampuni.',
    );
  }
  if (lower.contains('withdrawals are paused')) {
    return tr(
      'Withdrawals are paused while your account is suspended. Contact support.',
      'Huwezi kutoa pesa wakati akaunti yako imesimamishwa. Wasiliana na msaada.',
    );
  }
  if (lower.contains('valid mobile money number')) {
    return tr(
      'That mobile money number is not valid.',
      'Namba hiyo ya pesa ya simu si sahihi.',
    );
  }
  if (lower.contains('payment is already paid') ||
      RegExp(r'^job .* is already paid').hasMatch(lower)) {
    return tr('This trip is already paid.', 'Safari hii imeshalipwa.');
  }
  if (lower.contains('provider declined') ||
      lower.contains('snippe rejected')) {
    return tr(
      'The mobile money request was refused. Check the number and try again.',
      'Ombi la pesa ya simu limekataliwa. Angalia namba kisha ujaribu tena.',
    );
  }
  if (lower.startsWith('snippe ')) {
    return tr(
      'Mobile money is not responding. Try again in a few minutes.',
      'Huduma ya pesa ya simu haijibu. Jaribu tena baada ya dakika chache.',
    );
  }
  return null;
}
