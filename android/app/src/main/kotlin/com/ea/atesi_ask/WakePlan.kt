package com.ea.atesi_ask

import java.io.File
import java.io.InputStream

/** One preparation per scheduled occurrence, independent of the audible alarm. */
internal data class WakePlan(val kind: String, val at: Long) {
    companion object {
        const val LEAD_MS = 180_000L
        const val MAX_BYTES = 48L * 1024 * 1024
        val kinds = listOf("wake", "snooze", "test")
    }

    init { require(kind in kinds && at > 0) }
    val jobId get() = 77300 + kinds.indexOf(kind)
    val prepareAt get() = at - LEAD_MS
    val name get() = "wake-$kind-$at.mp3"
    fun inWindow(now: Long) = now >= prepareAt && now < at
    fun canRetry(now: Long) = at - now > 12_000L

    fun copy(input: InputStream, output: File, expected: Long, active: () -> Boolean) {
        require(expected != 0L && expected <= MAX_BYTES)
        val buffer = ByteArray(32 * 1024)
        var total = 0L
        output.outputStream().buffered().use { stream ->
            while (true) {
                check(active())
                val n = input.read(buffer)
                if (n < 0) break
                total += n
                require(total <= MAX_BYTES)
                stream.write(buffer, 0, n)
            }
        }
        require(total > 0 && (expected < 0 || total == expected))
    }
}
