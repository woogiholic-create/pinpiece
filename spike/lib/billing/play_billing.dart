import 'dart:async';

import 'package:flutter/services.dart';

/// 플레이 콘솔에 만들 평생이용권 상품 id. 콘솔의 '인앱 상품(일회성)'에 이 id로 만든다.
const lifetimeProductId = 'pinpiece_lifetime';

/// 플레이에서 받은 평생이용권 가격.
class LifetimeOffer {
  const LifetimeOffer({required this.price, required this.priceMicros, this.fullPrice, this.fullPriceMicros, this.offerToken});

  /// 지금 내는 가격(할인 중이면 할인가). 예: "$1.00", "₩1,400".
  final String price;
  final int priceMicros;

  /// 할인 중일 때만: 정가. 예: "$5.00".
  final String? fullPrice;
  final int? fullPriceMicros;

  /// 이 가격으로 사려면 넘겨야 하는 값(할인 혜택을 고른다).
  final String? offerToken;

  /// 홍보 기간(플레이 콘솔에 할인 혜택이 걸려 있음). 쿠폰 입력도 이때만 연다.
  bool get promo => fullPriceMicros != null && fullPriceMicros! > priceMicros;

  /// 할인율(%). 홍보 기간이 아니면 0.
  int get percentOff => promo ? (100 - priceMicros * 100 / fullPriceMicros!).round() : 0;
}

/// 구매 결과. pending 은 편의점 결제처럼 나중에 끝나는 결제.
enum PurchaseState { purchased, pending, none }

/// 구글 플레이 결제. 실제 결제는 native/android/PlayBilling.kt 가 한다.
/// 시험에서는 [PlayBilling.instance] 를 가짜로 바꾼다.
abstract class PlayBillingApi {
  /// 가격. 플레이에 연결할 수 없거나 상품이 없으면 null.
  Future<LifetimeOffer?> lifetimeOffer();

  /// 결제 창을 띄운다. 결과는 [purchases] 로 온다. 창을 못 띄웠으면 false.
  Future<bool> buy(LifetimeOffer offer);

  /// 이미 샀는지(다시 깔았거나 다른 기기). 확인할 수 없으면 null.
  Future<PurchaseState?> owned();

  /// 결제가 끝나거나 바뀔 때마다.
  Stream<PurchaseState> get purchases;
}

class PlayBilling implements PlayBillingApi {
  PlayBilling._() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'purchases') {
        final m = Map<Object?, Object?>.from(call.arguments as Map);
        _events.add(_state(m['state'] as String?));
      }
      return null;
    });
  }

  static PlayBillingApi instance = PlayBilling._();

  static const _ch = MethodChannel('pinpiece/billing');
  final _events = StreamController<PurchaseState>.broadcast();

  static PurchaseState _state(String? s) => switch (s) {
        'purchased' => PurchaseState.purchased,
        'pending' => PurchaseState.pending,
        _ => PurchaseState.none,
      };

  @override
  Stream<PurchaseState> get purchases => _events.stream;

  @override
  Future<LifetimeOffer?> lifetimeOffer() async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('offer', {'id': lifetimeProductId});
      if (m == null || m['price'] == null) return null;
      return LifetimeOffer(
        price: m['price'] as String,
        priceMicros: (m['priceMicros'] as num).toInt(),
        fullPrice: m['fullPrice'] as String?,
        fullPriceMicros: (m['fullPriceMicros'] as num?)?.toInt(),
        offerToken: m['offerToken'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> buy(LifetimeOffer offer) async {
    try {
      return await _ch.invokeMethod<bool>('buy', {'id': lifetimeProductId, 'offerToken': offer.offerToken}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<PurchaseState?> owned() async {
    try {
      final s = await _ch.invokeMethod<String>('owned', {'id': lifetimeProductId});
      return s == null ? null : _state(s);
    } catch (_) {
      return null;
    }
  }
}

/// 시험용 가짜 결제(플레이가 없는 에뮬레이터·단위 테스트).
class FakePlayBilling implements PlayBillingApi {
  FakePlayBilling({this.offer, this.state = PurchaseState.none});
  LifetimeOffer? offer;
  PurchaseState state;
  final _events = StreamController<PurchaseState>.broadcast();

  @override
  Future<LifetimeOffer?> lifetimeOffer() async => offer;

  @override
  Future<bool> buy(LifetimeOffer offer) async {
    state = PurchaseState.purchased;
    _events.add(state);
    return true;
  }

  @override
  Future<PurchaseState?> owned() async => state;

  @override
  Stream<PurchaseState> get purchases => _events.stream;
}
