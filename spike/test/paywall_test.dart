import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spike/billing/paywall.dart';
import 'package:spike/billing/play_billing.dart';
import 'package:spike/billing/quota.dart';
import 'package:spike/l10n/gen/app_localizations.dart';

void main() {
  testWidgets('paywall shows struck price, coupon unlocks and closes, buy sets owned', (t) async {
    PlayBilling.instance = FakePlayBilling(
        offer: const LifetimeOffer(
            price: r'$1.00', priceMicros: 1000000, fullPrice: r'$5.00', fullPriceMicros: 5000000, offerToken: 't'));
    final q = Quota(used: freePhotoLimit - 5);
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));
    final f = showPaywall(ctx, quota: q, store: null, need: 30);
    await t.pumpAndSettle();
    expect(find.text(r'$5.00'), findsOneWidget);
    expect(find.text(r'$1.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('paywall-partial')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('coupon-field')), 'wrong');
    await t.tap(find.byKey(const ValueKey('coupon-apply')));
    await t.pumpAndSettle();
    expect(find.text('쿠폰 문구가 맞지 않아요'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('coupon-field')), 'pinpiece1000');
    await t.tap(find.byKey(const ValueKey('coupon-apply')));
    await t.pumpAndSettle();
    expect(await f, PaywallChoice.all);
    expect(q.bonus, couponBonus);

    final g = showPaywall(ctx, quota: q, store: null);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('lifetime-buy')));
    await t.pumpAndSettle();
    expect(await g, PaywallChoice.all);
    expect(q.owned, isTrue);
  });
}
