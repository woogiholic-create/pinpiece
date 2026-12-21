import 'package:flutter_test/flutter_test.dart';
import 'package:spike/billing/play_billing.dart';
import 'package:spike/billing/quota.dart';

void main() {
  test('free 2000, coupon adds 1000 only during promo, once', () {
    final q = Quota(used: 1990);
    expect(q.remaining, 10);
    expect(q.allows(10), isTrue);
    expect(q.allows(11), isFalse);
    expect(q.redeem('PINPIECE1000', promo: false), CouponResult.closed);
    expect(q.redeem('nope', promo: true), CouponResult.wrong);
    expect(q.redeem(' pinpiece-1000 ', promo: true), CouponResult.ok);
    expect(q.remaining, 1010);
    expect(q.redeem('PINPIECE1000', promo: true), CouponResult.alreadyUsed);
    expect(q.limit, 3000);
  });

  test('lifetime owner has no limit', () {
    final q = Quota(used: 5000, owned: true);
    expect(q.remaining, isNull);
    expect(q.allows(100000), isTrue);
  });

  test('remaining never negative', () {
    expect(Quota(used: 2500).remaining, 0);
  });

  test('capCounts fills folders in order', () {
    expect(capCounts([5, 3, 4], 7), [5, 2, 0]);
    expect(capCounts([5, 3], 0), [0, 0]);
    expect(capCounts([2, 2], 10), [2, 2]);
  });

  test('offer promo and percent', () {
    const o = LifetimeOffer(price: r'$1.00', priceMicros: 1000000, fullPrice: r'$5.00', fullPriceMicros: 5000000);
    expect(o.promo, isTrue);
    expect(o.percentOff, 80);
    const p = LifetimeOffer(price: r'$5.00', priceMicros: 5000000);
    expect(p.promo, isFalse);
  });
}
