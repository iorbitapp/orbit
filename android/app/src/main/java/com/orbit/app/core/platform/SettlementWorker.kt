package com.orbit.app.core.platform

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.orbit.app.OrbitApplication
import java.io.IOException
import retrofit2.HttpException

/** 联网后自动补报事件并结算；幂等键由 Repository 持久化，重复执行不会重复扣减。 */
class SettlementWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val repository = (applicationContext as OrbitApplication).container.repository
        val sessionId = inputData.getString(KEY_SESSION_ID) ?: return Result.failure()
        if (!repository.hasAccount()) return Result.failure()
        val session = repository.sessionById(sessionId) ?: return Result.failure()
        if (session.status == "SETTLED" || session.status == "PROTECTED") return Result.success()
        if (runAttemptCount >= MAX_ATTEMPTS) {
            return Result.failure(workDataOf(KEY_ERROR to "达到自动重试上限，请在任务页手动重试"))
        }
        return try {
            repository.settle(
                sessionId = sessionId,
                exitRequested = inputData.getBoolean(KEY_EXIT_REQUESTED, false),
                protectedReason = inputData.getString(KEY_PROTECTED_REASON)
            )
            FocusMonitorService.stop(applicationContext)
            Result.success()
        } catch (e: IOException) {
            Result.retry()
        } catch (e: HttpException) {
            if (e.code() >= 500) Result.retry()
            else Result.failure(workDataOf(KEY_ERROR to "服务拒绝结算，请打开应用核对任务"))
        } catch (t: Throwable) {
            Result.failure(workDataOf(KEY_ERROR to (t.message ?: "结算失败")))
        }
    }

    companion object {
        const val KEY_SESSION_ID = "session_id"
        const val KEY_EXIT_REQUESTED = "exit_requested"
        const val KEY_PROTECTED_REASON = "protected_reason"
        private const val KEY_ERROR = "error"
        private const val MAX_ATTEMPTS = 10
    }
}
