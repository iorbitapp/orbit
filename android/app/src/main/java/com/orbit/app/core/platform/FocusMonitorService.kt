package com.orbit.app.core.platform

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.orbit.app.MainActivity
import com.orbit.app.OrbitApplication
import com.orbit.app.R
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.util.formatDuration
import com.orbit.app.core.util.remainingMillis
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * 专注监测前台服务：仅按用户授权读取前台应用切换事件，
 * 记录候选事件后由服务端按规则版本与限额结算；权限失效立即保护。
 */
class FocusMonitorService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private lateinit var usageStats: UsageStatsManager
    private lateinit var powerManager: PowerManager
    private var sessionId: String? = null
    private var plannedEndMs: Long = 0
    private var targetApps: Set<String> = emptySet()
    private var whitelist: Set<String> = emptySet()

    private val repository by lazy {
        (application as OrbitApplication).container.repository
    }

    override fun onCreate() {
        super.onCreate()
        usageStats = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val id = intent?.getStringExtra(EXTRA_SESSION) ?: return START_NOT_STICKY
        sessionId = id
        plannedEndMs = intent.getLongExtra(EXTRA_END_AT, 0L)
        targetApps = intent.getStringArrayListExtra(EXTRA_TARGETS)?.toSet() ?: emptySet()
        whitelist = intent.getStringArrayListExtra(EXTRA_WHITELIST)?.toSet() ?: emptySet()

        startForegroundCompat()
        scope.launch { monitorLoop(id) }
        return START_NOT_STICKY
    }

    private suspend fun monitorLoop(id: String) {
        var currentPackage: String? = null
        var segmentStart = 0L

        while (scope.isActive) {
            val now = System.currentTimeMillis()

            if (!UsageAccess.hasPermission(this)) {
                closeSegment(id, currentPackage, segmentStart, now)
                repository.protect(id, "PROTECTED_PERMISSION")
                try {
                    repository.settle(id, exitRequested = false, protectedReason = "PROTECTED_PERMISSION")
                } catch (t: Throwable) {
                    repository.scheduleSettlementRetry(id, false, "PROTECTED_PERMISSION")
                }
                stopSelf()
                return
            }

            if (!powerManager.isInteractive) {
                closeSegment(id, currentPackage, segmentStart, now)
                currentPackage = null
            } else {
                val pkg = foregroundPackage(now - 5_000, now)
                if (pkg != null && pkg != currentPackage) {
                    closeSegment(id, currentPackage, segmentStart, now)
                    currentPackage = pkg
                    segmentStart = now
                }
            }

            updateNotification(remainingMillis(plannedEndMs))

            if (plannedEndMs in 1..now) {
                closeSegment(id, currentPackage, segmentStart, now)
                try {
                    repository.settle(id, exitRequested = false, protectedReason = null)
                } catch (t: Throwable) {
                    repository.scheduleSettlementRetry(id, false, null)
                }
                stopSelf()
                return
            }
            delay(2_000)
        }
    }

    /** 仅目标应用且持续超过误触阈值才生成候选事件，白名单应用直接忽略。 */
    private suspend fun closeSegment(id: String, pkg: String?, startMs: Long, endMs: Long) {
        if (pkg == null || startMs <= 0) return
        if (pkg in whitelist || pkg !in targetApps) return
        if (endMs - startMs < TOUCH_THRESHOLD_MS) return
        if (!repository.isPunishmentEnabled()) return
        repository.recordEvent(
            sessionId = id,
            category = "short_video",
            appToken = pkg,
            appLabel = appLabel(pkg),
            startMs = startMs,
            endMs = endMs
        )
    }

    private fun foregroundPackage(from: Long, to: Long): String? {
        val events = usageStats.queryEvents(from, to)
        var lastPackage: String? = null
        val event = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val isForeground = event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    event.eventType == UsageEvents.Event.ACTIVITY_RESUMED)
            if (isForeground && event.packageName != packageName) {
                lastPackage = event.packageName
            }
        }
        return lastPackage
    }

    private fun appLabel(pkg: String): String = runCatching {
        val info = packageManager.getApplicationInfo(pkg, 0)
        packageManager.getApplicationLabel(info).toString()
    }.getOrDefault(pkg)

    private fun startForegroundCompat() {
        val notification = buildNotification(remainingMillis(plannedEndMs))
        ServiceCompat.startForeground(
            this,
            NOTIFICATION_ID,
            notification,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            } else {
                0
            }
        )
    }

    private fun updateNotification(remaining: Long) {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification(remaining))
    }

    private fun buildNotification(remaining: Long): Notification {
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_recent_history)
            .setContentTitle("专注进行中")
            .setContentText("剩余 ${formatDuration(remaining)}")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun createChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.monitor_channel_name),
            NotificationManager.IMPORTANCE_LOW
        ).apply { description = getString(R.string.monitor_channel_desc) }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    override fun onDestroy() {
        scope.cancel()
        sessionId = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val CHANNEL_ID = "orbit_focus_monitor"
        private const val NOTIFICATION_ID = 1001
        private const val TOUCH_THRESHOLD_MS = 3_000L
        private const val ACTION_STOP = "com.orbit.app.MONITOR_STOP"
        private const val EXTRA_SESSION = "session_id"
        private const val EXTRA_END_AT = "planned_end_ms"
        private const val EXTRA_TARGETS = "target_apps"
        private const val EXTRA_WHITELIST = "whitelist_apps"

        fun start(context: Context, session: SessionEntity) {
            val intent = Intent(context, FocusMonitorService::class.java).apply {
                action = "com.orbit.app.MONITOR_START"
                putExtra(EXTRA_SESSION, session.sessionId)
                putExtra(EXTRA_END_AT, session.plannedEndMs)
                putStringArrayListExtra(
                    EXTRA_TARGETS,
                    ArrayList(session.targetApps.split(",").filter { it.isNotBlank() })
                )
                putStringArrayListExtra(
                    EXTRA_WHITELIST,
                    ArrayList(session.whitelistApps.split(",").filter { it.isNotBlank() })
                )
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FocusMonitorService::class.java))
        }
    }
}
