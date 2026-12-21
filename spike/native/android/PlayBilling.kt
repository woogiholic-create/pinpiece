// 구글 플레이 결제(평생이용권 한 가지). Dart 쪽은 lib/billing/play_billing.dart.
// tools/make_apk.py 가 MainActivity.kt 옆으로 복사하고, app/build.gradle 에 billing 라이브러리를 넣는다.
package dev.pinpiece.spike

import android.app.Activity
import android.os.Handler
import android.os.Looper
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.text.NumberFormat
import java.util.Currency

class PlayBilling(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "pinpiece/billing")
    private val main = Handler(Looper.getMainLooper())
    private val details = HashMap<String, ProductDetails>()

    private val client: BillingClient = BillingClient.newBuilder(activity)
        .setListener { result, purchases -> onPurchases(result, purchases) }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .build()

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id") ?: ""
            when (call.method) {
                "offer" -> connected({ result.success(null) }) { offer(id) { result.success(it) } }
                "buy" -> connected({ result.success(false) }) { buy(id, call.argument<String>("offerToken")) { result.success(it) } }
                "owned" -> connected({ result.success(null) }) { owned(id) { result.success(it) } }
                else -> result.notImplemented()
            }
        }
    }

    /** 플레이에 붙은 뒤 [then]. 못 붙으면 [fail]. 결과는 화면 스레드에서 돌려준다. */
    private fun connected(fail: () -> Unit, then: () -> Unit) {
        if (client.isReady) {
            then()
            return
        }
        try {
            client.startConnection(object : BillingClientStateListener {
                private var done = false
                override fun onBillingSetupFinished(r: BillingResult) {
                    if (done) return
                    done = true
                    main.post { if (r.responseCode == BillingClient.BillingResponseCode.OK) then() else fail() }
                }

                override fun onBillingServiceDisconnected() {
                    if (done) return
                    done = true
                    main.post(fail)
                }
            })
        } catch (_: Exception) {
            fail()
        }
    }

    private fun format(micros: Long, currency: String): String = try {
        val f = NumberFormat.getCurrencyInstance()
        f.currency = Currency.getInstance(currency)
        f.format(micros / 1_000_000.0)
    } catch (_: Exception) {
        "%.2f %s".format(micros / 1_000_000.0, currency)
    }

    /** 가장 싼 구매 옵션(할인 혜택이 걸려 있으면 그것)과 정가. */
    private fun offer(id: String, done: (Map<String, Any?>?) -> Unit) {
        val params = QueryProductDetailsParams.newBuilder().setProductList(
            listOf(
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(id).setProductType(BillingClient.ProductType.INAPP).build()
            )
        ).build()
        client.queryProductDetailsAsync(params) { r, res ->
            val pd = res.productDetailsList.firstOrNull()
            val out: Map<String, Any?>? = if (r.responseCode != BillingClient.BillingResponseCode.OK || pd == null) null else {
                details[id] = pd
                val offers = pd.oneTimePurchaseOfferDetailsList ?: listOfNotNull(pd.oneTimePurchaseOfferDetails)
                val best = offers.minByOrNull { it.priceAmountMicros }
                if (best == null) null else {
                    // 정가: 할인 혜택이 알려 주는 정가, 없으면 옵션 중 가장 비싼 값.
                    val full = best.fullPriceMicros ?: offers.maxOf { it.priceAmountMicros }
                    mapOf(
                        "price" to best.formattedPrice,
                        "priceMicros" to best.priceAmountMicros,
                        "fullPrice" to if (full > best.priceAmountMicros) format(full, best.priceCurrencyCode) else null,
                        "fullPriceMicros" to if (full > best.priceAmountMicros) full else null,
                        "offerToken" to best.offerToken,
                    )
                }
            }
            main.post { done(out) }
        }
    }

    private fun buy(id: String, offerToken: String?, done: (Boolean) -> Unit) {
        val pd = details[id]
        if (pd == null) {
            done(false)
            return
        }
        val p = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(pd)
        if (!offerToken.isNullOrEmpty()) p.setOfferToken(offerToken)
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(p.build())).build()
        val r = client.launchBillingFlow(activity, flow)
        done(r.responseCode == BillingClient.BillingResponseCode.OK)
    }

    private fun owned(id: String, done: (String?) -> Unit) {
        client.queryPurchasesAsync(
            QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build()
        ) { r, list ->
            if (r.responseCode != BillingClient.BillingResponseCode.OK) {
                main.post { done(null) }
                return@queryPurchasesAsync
            }
            val mine = list.filter { it.products.contains(id) }
            mine.forEach { acknowledge(it) }
            val state = when {
                mine.any { it.purchaseState == Purchase.PurchaseState.PURCHASED } -> "purchased"
                mine.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> "pending"
                else -> "none"
            }
            main.post { done(state) }
        }
    }

    /** 결제를 확인(acknowledge)하지 않으면 3일 뒤 플레이가 환불한다. */
    private fun acknowledge(p: Purchase) {
        if (p.purchaseState != Purchase.PurchaseState.PURCHASED || p.isAcknowledged) return
        client.acknowledgePurchase(
            AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()
        ) { }
    }

    private fun onPurchases(r: BillingResult, purchases: List<Purchase>?) {
        val state = when {
            r.responseCode != BillingClient.BillingResponseCode.OK -> "none"
            purchases.isNullOrEmpty() -> "none"
            purchases.any { it.purchaseState == Purchase.PurchaseState.PURCHASED } -> "purchased"
            purchases.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> "pending"
            else -> "none"
        }
        purchases?.forEach { acknowledge(it) }
        // 이미 산 상품을 또 사려 하면 ITEM_ALREADY_OWNED: 산 것으로 본다.
        val s = if (r.responseCode == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) "purchased" else state
        main.post { channel.invokeMethod("purchases", mapOf("state" to s)) }
    }
}
