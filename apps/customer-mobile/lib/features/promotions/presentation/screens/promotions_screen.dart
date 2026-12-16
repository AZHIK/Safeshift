import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_client.dart';
import '../../../../core/theme/text_styles.dart';
import '../../data/promo_repository.dart';

final _tzs = NumberFormat('#,##0');

final availablePromosProvider = FutureProvider.autoDispose<List<PromoOffer>>((
  ref,
) {
  return PromoRepository(ref.watch(supabaseProvider)).availablePromos();
});

/// Customer-facing offer catalogue. A code can be copied or passed directly
/// back to the ride flow, where quote calculation verifies its final value.
class PromotionsScreen extends ConsumerWidget {
  const PromotionsScreen({super.key});

  Future<void> _useOffer(
    BuildContext context,
    WidgetRef ref,
    PromoOffer offer,
  ) async {
    await Clipboard.setData(ClipboardData(text: offer.code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '${offer.code} is ready to use. Set your route to confirm the discount.',
            '${offer.code} iko tayari kutumika. Weka safari yako kuthibitisha punguzo.',
          ),
        ),
      ),
    );
    context.go('/home?promo=${Uri.encodeComponent(offer.code)}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(availablePromosProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Promotions', 'Ofa'))),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(availablePromosProvider),
        child: offers.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 96),
              Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              Text(
                tr('Offers could not be loaded.', 'Ofa hazikuweza kupakiwa.'),
                textAlign: TextAlign.center,
                style: TextStyles.title,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(availablePromosProvider),
                child: Text(tr('Try again', 'Jaribu tena')),
              ),
            ],
          ),
          data: (items) => items.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const SizedBox(height: 96),
                    Icon(
                      Icons.local_offer_outlined,
                      size: 48,
                      color: context.colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr('No offers right now', 'Hakuna ofa kwa sasa'),
                      textAlign: TextAlign.center,
                      style: TextStyles.title,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(
                        'New offers will appear here when you are eligible.',
                        'Ofa mpya zitaonekana hapa ukistahili.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyles.body.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: [
                    Text(
                      tr('Offers for you', 'Ofa zako'),
                      style: TextStyles.headline,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Choose an offer and we will check it against your route before booking.',
                        'Chagua ofa; tutaihifadhi na kuikagua kwa safari yako kabla ya kuagiza.',
                      ),
                      style: TextStyles.body.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    for (final offer in items) ...[
                      _PromoOfferCard(
                        offer: offer,
                        onUse: () => _useOffer(context, ref, offer),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _PromoOfferCard extends StatelessWidget {
  const _PromoOfferCard({required this.offer, required this.onUse});

  final PromoOffer offer;
  final VoidCallback onUse;

  String get _currency =>
      offer.currencyCode?.isNotEmpty == true ? offer.currencyCode! : 'TZS';

  String _discountLabel() {
    return switch (offer.discountType) {
      'percentage' => '${offer.discountValue.round()}% off',
      'capped_percentage' =>
        offer.maxDiscountAmount == null
            ? '${offer.discountValue.round()}% off'
            : '${offer.discountValue.round()}% off, up to $_currency ${_tzs.format(offer.maxDiscountAmount!.round())}',
      'free_ride' => tr('Free ride', 'Safari bure'),
      _ => '$_currency ${_tzs.format(offer.discountValue.round())} off',
    };
  }

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onUse,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: context.colors.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.local_offer_rounded,
                color: context.colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.name,
                    style: TextStyles.title.copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _discountLabel(),
                    style: TextStyles.body.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (offer.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 6),
                    Text(
                      offer.description!,
                      style: TextStyles.caption.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _CodePill(code: offer.code),
                      if (offer.minPurchaseAmount > 0)
                        Text(
                          tr(
                            'Min. $_currency ${_tzs.format(offer.minPurchaseAmount.round())}',
                            'Kiwango cha chini $_currency ${_tzs.format(offer.minPurchaseAmount.round())}',
                          ),
                          style: TextStyles.caption.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (offer.requiresQuoteCheck) ...[
                    const SizedBox(height: 7),
                    Text(
                      tr(
                        'Available for selected service zones; confirmed after you set a pickup.',
                        'Inapatikana kwa maeneo maalum; thibitisha baada ya kuweka mahali pa kuchukua.',
                      ),
                      style: TextStyles.caption.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (offer.validTo != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      tr(
                        'Ends ${DateFormat.MMMd().format(offer.validTo!.toLocal())}',
                        'Inaisha ${DateFormat.MMMd().format(offer.validTo!.toLocal())}',
                      ),
                      style: TextStyles.caption.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: onUse,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(tr('Use offer', 'Tumia ofa')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CodePill extends StatelessWidget {
  const _CodePill({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: context.colors.secondaryContainer,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      code,
      style: TextStyles.caption.copyWith(
        color: context.colors.onSecondaryContainer,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    ),
  );
}
