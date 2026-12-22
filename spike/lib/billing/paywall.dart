import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/gen/app_localizations.dart';
import '../store/app_store.dart';
import '../ui/palette.dart';
import 'play_billing.dart';
import 'quota.dart';

/// 이용권 창에서 고른 것.
enum PaywallChoice {
  /// 이제 다 정리할 수 있다(이용권을 샀거나 쿠폰으로 충분해졌다).
  all,

  /// 남은 무료 수만큼만 정리한다.
  partial,

  /// 닫았다.
  cancel,
}

/// 이용권 창. [need] 장을 정리하려는데 무료 수가 모자랄 때, 또는 설정에서([need] 0) 연다.
Future<PaywallChoice> showPaywall(BuildContext context,
    {required Quota quota, required AppStore? store, int need = 0}) async {
  final r = await showModalBottomSheet<PaywallChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Paywall(quota: quota, store: store, need: need),
  );
  return r ?? PaywallChoice.cancel;
}

class _Paywall extends StatefulWidget {
  const _Paywall({required this.quota, required this.store, required this.need});
  final Quota quota;
  final AppStore? store;
  final int need;

  @override
  State<_Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<_Paywall> {
  LifetimeOffer? _offer;
  bool _loading = true;
  bool _buying = false;
  String? _msg;
  final _coupon = TextEditingController();
  StreamSubscription<PurchaseState>? _sub;

  Quota get q => widget.quota;

  @override
  void initState() {
    super.initState();
    _sub = PlayBilling.instance.purchases.listen(_onPurchase);
    PlayBilling.instance.lifetimeOffer().then((o) {
      if (mounted) {
        setState(() {
          _offer = o;
          _loading = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _coupon.dispose();
    super.dispose();
  }

  Future<void> _onPurchase(PurchaseState s) async {
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    if (s == PurchaseState.purchased) {
      q.owned = true;
      await q.save(widget.store);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l.lifetimeThanks)));
      Navigator.pop(context, PaywallChoice.all);
    } else {
      setState(() {
        _buying = false;
        _msg = s == PurchaseState.pending ? l.lifetimePending : null;
      });
    }
  }

  Future<void> _buy() async {
    final o = _offer;
    if (o == null) return;
    setState(() {
      _buying = true;
      _msg = null;
    });
    final ok = await PlayBilling.instance.buy(o);
    if (!ok && mounted) setState(() => _buying = false);
  }

  Future<void> _restore(AppLocalizations l) async {
    final s = await PlayBilling.instance.owned();
    if (!mounted) return;
    if (s == PurchaseState.purchased) {
      await _onPurchase(s!);
    } else {
      setState(() => _msg = s == PurchaseState.pending
          ? l.lifetimePending
          : (s == null ? l.lifetimeUnavailable : l.lifetimeRestoreNone));
    }
  }

  Future<void> _applyCoupon(AppLocalizations l) async {
    final r = q.redeem(_coupon.text, promo: _offer?.promo ?? false);
    if (r == CouponResult.ok) await q.save(widget.store);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    // 쿠폰으로 이번 정리를 다 할 수 있게 됐으면 바로 닫고 계속한다(넣었다는 말은 아래 알림으로).
    if (r == CouponResult.ok && widget.need > 0 && q.allows(widget.need)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l.couponOk(couponBonus))));
      Navigator.pop(context, PaywallChoice.all);
      return;
    }
    setState(() => _msg = switch (r) {
          CouponResult.ok => l.couponOk(couponBonus),
          CouponResult.wrong => l.couponWrong,
          CouponResult.alreadyUsed => l.couponUsed,
          CouponResult.closed => l.couponClosed,
        });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final left = q.remaining ?? 0;
    final o = _offer;
    final title = q.owned
        ? l.lifetimeOwned
        : (left == 0 ? l.paywallTitleOut(q.limit) : l.paywallTitleLeft(left));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          key: const ValueKey('paywall'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (!q.owned)
              Text(
                [
                  l.quotaUsage(q.limit, q.used),
                  if (q.bonus > 0) l.quotaCouponIncluded(q.bonus),
                  if (widget.need > 0) l.paywallNeed(widget.need),
                ].join(' · '),
                style: TextStyle(color: Pin.sub, fontSize: 13.5),
              ),
            if (!q.owned) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Pin.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Pin.accent.withValues(alpha: 0.35)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.all_inclusive, color: Pin.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(l.lifetimeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(l.lifetimeDesc, style: TextStyle(color: Pin.sub, fontSize: 13.5)),
                  const SizedBox(height: 10),
                  if (_loading)
                    const LinearProgressIndicator()
                  else if (o == null)
                    Text(l.lifetimeUnavailable, style: TextStyle(color: Pin.sub, fontSize: 13))
                  else
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                      if (o.promo) ...[
                        Text(o.fullPrice!,
                            key: const ValueKey('lifetime-full-price'),
                            style: TextStyle(
                                color: Pin.sub,
                                fontSize: 16,
                                decoration: TextDecoration.lineThrough,
                                decorationThickness: 2)),
                      ],
                      Text(o.price,
                          key: const ValueKey('lifetime-price'),
                          style: TextStyle(color: Pin.accentDeep, fontSize: 26, fontWeight: FontWeight.w900)),
                      if (o.promo)
                        Container(
                          key: const ValueKey('lifetime-promo'),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Pin.accent, borderRadius: BorderRadius.circular(10)),
                          child: Text(l.lifetimePromo(o.percentOff),
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                    ]),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('lifetime-buy'),
                    onPressed: o == null || _buying ? null : _buy,
                    icon: _buying
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.shopping_bag_outlined),
                    label: Text(l.lifetimeBuy),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  ),
                ]),
              ),
              if (o != null && o.promo) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('coupon-field'),
                      controller: _coupon,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: l.couponHint,
                        prefixIcon: const Icon(Icons.confirmation_number_outlined),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _applyCoupon(l),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey('coupon-apply'),
                    onPressed: () => _applyCoupon(l),
                    child: Text(l.couponApply),
                  ),
                ]),
              ],
            ],
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_msg!,
                    key: const ValueKey('paywall-msg'),
                    style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 12),
            if (!q.owned && widget.need > 0 && left > 0)
              OutlinedButton(
                key: const ValueKey('paywall-partial'),
                onPressed: () => Navigator.pop(context, PaywallChoice.partial),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: Text(l.paywallPartial(left)),
              ),
            Wrap(alignment: WrapAlignment.spaceBetween, children: [
              if (!q.owned)
                TextButton(
                  key: const ValueKey('lifetime-restore'),
                  onPressed: () => _restore(l),
                  child: Text(l.lifetimeRestore),
                ),
              TextButton(
                key: const ValueKey('paywall-later'),
                onPressed: () => Navigator.pop(context, q.allows(widget.need) && widget.need > 0 ? PaywallChoice.all : PaywallChoice.cancel),
                child: Text(l.paywallLater),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
