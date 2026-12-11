package com.orbit.app.core.platform

import androidx.activity.ComponentActivity
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams

/** Google Play 真实购买链路；购买令牌只在内存传递，服务端确认后才完成确认。 */
class PlayBillingManager(
    private val activity: ComponentActivity,
    private val userId: () -> String?,
    private val onVerify: (productId: String, purchaseToken: String, done: (Boolean) -> Unit) -> Unit,
    private val onError: (String) -> Unit
) : PurchasesUpdatedListener {
    private val client = BillingClient.newBuilder(activity)
        .setListener(this)
        .enablePendingPurchases(
            PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()
        )
        .build()
    private var pendingAction: (() -> Unit)? = null

    fun purchase(productId: String) = withConnection { queryProduct(productId) }

    fun restorePurchases() = withConnection { restoreWhenConnected() }

    private fun withConnection(action: () -> Unit) {
        if (client.isReady) {
            action()
            return
        }
        pendingAction = action
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                if (result.responseCode == BillingClient.BillingResponseCode.OK) {
                    pendingAction?.invoke()
                } else {
                    onError("无法连接 Google Play（${result.responseCode}），请确认设备与商店账户可用")
                }
                pendingAction = null
            }

            override fun onBillingServiceDisconnected() = Unit
        })
    }

    private fun queryProduct(productId: String) {
        val product = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(productId)
            .setProductType(BillingClient.ProductType.SUBS)
            .build()
        client.queryProductDetailsAsync(
            QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()
        ) { result, details ->
            if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                onError("读取订阅商品失败（${result.responseCode}）")
                return@queryProductDetailsAsync
            }
            val detail = details.firstOrNull()
            val offerToken = detail?.subscriptionOfferDetails?.firstOrNull()?.offerToken
            if (detail == null || offerToken == null) {
                onError("订阅商品尚未在 Google Play 控制台配置或当前账户不可购买")
                return@queryProductDetailsAsync
            }
            val productParam = BillingFlowParams.ProductDetailsParams.newBuilder()
                .setProductDetails(detail)
                .setOfferToken(offerToken)
                .build()
            val paramsBuilder = BillingFlowParams.newBuilder()
                .setProductDetailsParamsList(listOf(productParam))
            userId()?.let { paramsBuilder.setObfuscatedAccountId(it) }
            val launchResult = client.launchBillingFlow(activity, paramsBuilder.build())
            if (launchResult.responseCode != BillingClient.BillingResponseCode.OK) {
                onError("无法打开支付页（${launchResult.responseCode}）")
            }
        }
    }

    private fun restoreWhenConnected() {
        client.queryPurchasesAsync(
            QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        ) { result, purchases ->
            if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                onError("恢复购买失败（${result.responseCode}）")
                return@queryPurchasesAsync
            }
            val purchased = purchases.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
            if (purchased.isEmpty()) onError("当前 Google Play 账户没有可恢复的订阅")
            purchased.forEach(::verify)
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        when (result.responseCode) {
            BillingClient.BillingResponseCode.OK -> purchases.orEmpty()
                .filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
                .forEach(::verify)
            BillingClient.BillingResponseCode.USER_CANCELED -> Unit
            BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> restoreWhenConnected()
            else -> onError("支付未完成（${result.responseCode}），未向服务端声明订阅成功")
        }
    }

    private fun verify(purchase: Purchase) {
        val productId = purchase.products.firstOrNull() ?: return
        onVerify(productId, purchase.purchaseToken) { verified ->
            if (verified && !purchase.isAcknowledged) {
                client.acknowledgePurchase(
                    AcknowledgePurchaseParams.newBuilder()
                        .setPurchaseToken(purchase.purchaseToken)
                        .build()
                ) { result ->
                    if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                        onError("订阅已校验，但 Play 确认失败，请点击“恢复购买”重试")
                    }
                }
            }
        }
    }

    fun close() {
        pendingAction = null
        client.endConnection()
    }
}
