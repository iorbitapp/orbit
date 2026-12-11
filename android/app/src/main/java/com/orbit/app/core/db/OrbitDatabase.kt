package com.orbit.app.core.db

import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import android.content.Context
import kotlinx.coroutines.flow.Flow

/** 本地任务：断网/杀进程后的恢复依据，权威时间来自 startAtMs 与 plannedEndMs。 */
@Entity(tableName = "local_session")
data class SessionEntity(
    @PrimaryKey val sessionId: String,
    val status: String,
    val mode: String,
    val durationSec: Int,
    val holdAmount: Int,
    val title: String?,
    val startAtMs: Long,
    val plannedEndMs: Long,
    val ruleVersion: String,
    val targetApps: String,
    val whitelistApps: String,
    val protectionReason: String? = null,
    val resultJson: String? = null,
    val createdAtMs: Long = System.currentTimeMillis()
)

/** 本地事件 outbox：先落库，联网后按 eventId 幂等补报。 */
@Entity(tableName = "local_event")
data class EventEntity(
    @PrimaryKey val eventId: String,
    val sessionId: String,
    val category: String,
    val appToken: String,
    val appLabel: String,
    val startAtMs: Long,
    val endAtMs: Long,
    val confidence: Double,
    val uploaded: Boolean = false,
    val dedupKey: String
)

/** 用户为应用设定的类别：目标应用（扣除）或白名单（放行）。 */
@Entity(tableName = "app_rule")
data class AppRuleEntity(
    @PrimaryKey val packageName: String,
    val label: String,
    val category: String,
    val whitelisted: Boolean
)

@Dao
interface SessionDao {
    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(session: SessionEntity)

    @Query("SELECT * FROM local_session WHERE sessionId = :id")
    suspend fun byId(id: String): SessionEntity?

    @Query("SELECT * FROM local_session WHERE status IN ('ACTIVE','EXIT_CONFIRM') ORDER BY createdAtMs DESC LIMIT 1")
    suspend fun active(): SessionEntity?

    @Query("SELECT * FROM local_session WHERE status IN ('ACTIVE','EXIT_CONFIRM') ORDER BY createdAtMs DESC LIMIT 1")
    fun observeActive(): Flow<SessionEntity?>

    @Query("SELECT * FROM local_session ORDER BY createdAtMs DESC")
    fun observeAll(): Flow<List<SessionEntity>>

    @Query("UPDATE local_session SET status = :status, resultJson = :resultJson, protectionReason = :reason WHERE sessionId = :id")
    suspend fun updateStatus(id: String, status: String, resultJson: String?, reason: String?)
}

@Dao
interface EventDao {
    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insert(event: EventEntity)

    @Query("SELECT * FROM local_event WHERE sessionId = :sessionId AND uploaded = 0 ORDER BY startAtMs")
    suspend fun pending(sessionId: String): List<EventEntity>

    @Query("SELECT COUNT(*) FROM local_event WHERE sessionId = :sessionId")
    suspend fun countFor(sessionId: String): Int

    @Query("UPDATE local_event SET uploaded = 1 WHERE eventId IN (:ids)")
    suspend fun markUploaded(ids: List<String>)

    @Query("SELECT * FROM local_event WHERE sessionId = :sessionId ORDER BY startAtMs")
    suspend fun eventsFor(sessionId: String): List<EventEntity>
}

@Dao
interface AppRuleDao {
    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertAll(rules: List<AppRuleEntity>)

    @Query("SELECT * FROM app_rule ORDER BY whitelisted ASC, label ASC")
    fun observeAll(): Flow<List<AppRuleEntity>>

    @Query("SELECT * FROM app_rule")
    suspend fun all(): List<AppRuleEntity>

    @Query("DELETE FROM app_rule WHERE packageName = :packageName")
    suspend fun delete(packageName: String)
}

@Database(
    entities = [SessionEntity::class, EventEntity::class, AppRuleEntity::class],
    version = 1,
    exportSchema = false
)
abstract class OrbitDatabase : RoomDatabase() {
    abstract fun sessionDao(): SessionDao
    abstract fun eventDao(): EventDao
    abstract fun appRuleDao(): AppRuleDao

    companion object {
        @Volatile
        private var instance: OrbitDatabase? = null

        fun get(context: Context): OrbitDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(
                context.applicationContext,
                OrbitDatabase::class.java,
                "orbit.db"
            ).build().also { instance = it }
        }
    }
}
