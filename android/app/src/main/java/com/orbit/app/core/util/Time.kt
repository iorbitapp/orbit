package com.orbit.app.core.util

import java.time.Instant
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

private val clockFormatter = DateTimeFormatter.ofPattern("HH:mm")

/** 服务端可能返回带时区或 SQLite 直出的无时区时间，统一转成毫秒。 */
fun isoToMillis(value: String): Long = runCatching {
    OffsetDateTime.parse(value).toInstant().toEpochMilli()
}.recoverCatching {
    LocalDateTime.parse(value).toInstant(ZoneOffset.UTC).toEpochMilli()
}.recoverCatching {
    Instant.parse(value).toEpochMilli()
}.getOrDefault(System.currentTimeMillis())

fun millisToIso(ms: Long): String = Instant.ofEpochMilli(ms).toString()

fun remainingMillis(plannedEndMs: Long, now: Long = System.currentTimeMillis()): Long =
    (plannedEndMs - now).coerceAtLeast(0)

fun formatDuration(ms: Long): String {
    val totalSeconds = ms / 1000
    val minutes = totalSeconds / 60
    val seconds = totalSeconds % 60
    return "%02d:%02d".format(minutes, seconds)
}

fun formatClock(ms: Long): String =
    Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()).format(clockFormatter)

fun formatMinutes(totalSeconds: Int): String = "${totalSeconds / 60} 分钟"

fun formatDate(ms: Long): String =
    Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault())
        .format(DateTimeFormatter.ofPattern("M月d日 HH:mm"))
