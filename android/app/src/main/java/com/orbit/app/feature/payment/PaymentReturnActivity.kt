package com.orbit.app.feature.payment

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import com.orbit.app.MainActivity

/**
 * 收银台 App Link 回跳入口。只记录平台订单号，随后回到充值页由服务端确认结果；
 * 任何"用户已付款"的页面返回都不会被当作入账依据。
 */
class PaymentReturnActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val orderNo = intent?.data?.getQueryParameter("out_trade_no")
        if (!orderNo.isNullOrBlank()) {
            getSharedPreferences(PREFS, MODE_PRIVATE)
                .edit()
                .putString(KEY_RETURN_ORDER, orderNo)
                .apply()
        }
        startActivity(
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
        )
        finish()
    }

    companion object {
        const val PREFS = "orbit_payment_return"
        const val KEY_RETURN_ORDER = "return_order_no"
    }
}
