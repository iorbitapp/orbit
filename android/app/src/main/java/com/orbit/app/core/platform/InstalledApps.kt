package com.orbit.app.core.platform

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

data class InstalledApp(val packageName: String, val label: String)

/** 列出可启动应用供用户选择目标应用/白名单，不上传应用清单。 */
object InstalledApps {

    suspend fun load(context: Context, includeSystem: Boolean = false): List<InstalledApp> =
        withContext(Dispatchers.IO) {
            val apps = query(context, includeSystem)
            // 新设备或模拟器可能只有系统应用；此时回退到系统应用，避免选择器空白导致任务无法开始。
            if (apps.isEmpty() && !includeSystem) query(context, includeSystem = true) else apps
        }

    private fun query(context: Context, includeSystem: Boolean): List<InstalledApp> {
        val pm = context.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(intent, 0)
            .asSequence()
            .mapNotNull { info ->
                val pkg = info.activityInfo?.packageName ?: return@mapNotNull null
                val appInfo = info.activityInfo?.applicationInfo ?: return@mapNotNull null
                val isSystem = (appInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
                if (!includeSystem && isSystem) return@mapNotNull null
                if (pkg == context.packageName) return@mapNotNull null
                InstalledApp(pkg, pm.getApplicationLabel(appInfo).toString())
            }
            .distinctBy { it.packageName }
            .sortedBy { it.label }
            .toList()
    }

    fun isInstalled(context: Context, packageName: String): Boolean =
        runCatching { context.packageManager.getPackageInfo(packageName, 0) }.isSuccess

    @Suppress("unused")
    fun packageManager(context: Context): PackageManager = context.packageManager
}
