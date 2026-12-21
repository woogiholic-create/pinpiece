import '../store/app_store.dart';

/// 무료로 정리할 수 있는 사진·동영상 수.
const freePhotoLimit = 2000;

/// 홍보 쿠폰을 넣으면 더해지는 수.
const couponBonus = 1000;

/// 홍보 쿠폰 문구(대소문자·띄어쓰기는 가리지 않는다). 바꾸려면 이 값만 바꾸고 새 버전을 낸다.
const promoCouponCode = 'PINPIECE1000';

/// 쿠폰 문구를 비교하기 쉬운 꼴로(대문자, 띄어쓰기·- 없앰).
String normalizeCoupon(String s) => s.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');

enum CouponResult { ok, wrong, alreadyUsed, closed }

/// 무료 개수·쿠폰·평생이용권. 이 기기에만 저장한다(앱을 지우면 무료 개수는 처음부터, 평생이용권은 플레이에서 되살린다).
class Quota {
  Quota({this.used = 0, this.bonus = 0, this.owned = false, this.freeLimit = freePhotoLimit});

  /// 지금까지 정리한 사진·동영상 수.
  int used;

  /// 쿠폰으로 더해진 수(0 또는 [couponBonus]).
  int bonus;

  /// 평생이용권을 샀는지.
  bool owned;

  /// 시험에서 줄여 쓸 수 있게 둔다.
  int freeLimit;

  int get limit => freeLimit + bonus;

  /// 남은 무료 수. 평생이용권이면 null(제한 없음).
  int? get remaining => owned ? null : (limit - used).clamp(0, limit);

  /// [n]장을 지금 다 정리할 수 있는지.
  bool allows(int n) => owned || n <= (remaining ?? n);

  /// 쿠폰 넣기. [promo] 는 홍보 기간인지(플레이에 할인이 걸려 있는지).
  CouponResult redeem(String code, {required bool promo}) {
    if (!promo) return CouponResult.closed;
    if (normalizeCoupon(code) != normalizeCoupon(promoCouponCode)) return CouponResult.wrong;
    if (bonus > 0) return CouponResult.alreadyUsed;
    bonus = couponBonus;
    return CouponResult.ok;
  }

  static Future<Quota> load(AppStore? store) async {
    if (store == null) return Quota();
    return Quota(
      used: int.tryParse(await store.setting('quota_used') ?? '') ?? 0,
      bonus: int.tryParse(await store.setting('quota_bonus') ?? '') ?? 0,
      owned: await store.setting('lifetime_owned') == '1',
    );
  }

  Future<void> save(AppStore? store) async {
    if (store == null) return;
    await store.setSetting('quota_used', '$used');
    await store.setSetting('quota_bonus', '$bonus');
    await store.setSetting('lifetime_owned', owned ? '1' : '0');
  }
}

/// 남은 수 [cap] 만큼만 정리하도록 묶음마다 몇 장씩 할지 앞에서부터 나눈다.
/// 예: 묶음 [5, 3, 4], cap 7 → [5, 2, 0].
List<int> capCounts(List<int> sizes, int cap) {
  var left = cap;
  return [
    for (final s in sizes)
      () {
        final n = s < left ? s : left;
        left -= n;
        return n < 0 ? 0 : n;
      }(),
  ];
}
