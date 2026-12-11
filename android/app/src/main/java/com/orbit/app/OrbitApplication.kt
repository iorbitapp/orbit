package com.orbit.app

import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.orbit.app.core.data.OrbitRepository
import com.orbit.app.core.db.OrbitDatabase
import com.orbit.app.core.network.ApiClient
import com.orbit.app.core.network.TokenHolder
import com.orbit.app.core.network.OrbitApi

/** 手写依赖容器：模块少、依赖单向，避免为 MVP 引入额外框架。 */
class AppContainer(context: Context) {
    private val appContext = context.applicationContext

    val prefs: SharedPreferences = createSecurePrefs(appContext)
    val tokenHolder = TokenHolder()

    val database: OrbitDatabase by lazy { OrbitDatabase.get(appContext) }

    val api: OrbitApi by lazy {
        tokenHolder.token = prefs.getString("access_token", null)
        ApiClient.create(BuildConfig.ORBIT_BASE_URL, tokenHolder)
    }

    val repository: OrbitRepository by lazy {
        OrbitRepository(appContext, database, api, prefs, tokenHolder)
    }

    private fun createSecurePrefs(context: Context): SharedPreferences {
        val masterKey = MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        val secure = EncryptedSharedPreferences.create(
            context,
            "orbit_secure_prefs",
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
        // 一次性迁移早期版本的本地令牌与结算幂等键，成功后删除明文副本。
        val legacy = context.getSharedPreferences("orbit_prefs", Context.MODE_PRIVATE)
        if (legacy.all.isNotEmpty()) {
            val editor = secure.edit()
            legacy.all.forEach { (key, value) ->
                when (value) {
                    is String -> editor.putString(key, value)
                    is Boolean -> editor.putBoolean(key, value)
                }
            }
            editor.apply()
            legacy.edit().clear().apply()
        }
        return secure
    }
}

class OrbitApplication : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
    }
}
