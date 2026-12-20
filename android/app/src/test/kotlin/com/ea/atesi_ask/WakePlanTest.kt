package com.ea.atesi_ask

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class WakePlanTest {
    @get:Rule val files = TemporaryFolder()
    private val nine = 9 * 3600_000L
    private val wake = WakePlan("wake", nine)

    @Test fun prepareThreeMinutesEarlyWithoutMovingAlarm() {
        assertEquals(8 * 3600_000L + 57 * 60_000L, wake.prepareAt)
        assertEquals(nine, wake.at)
        assertFalse(wake.inWindow(wake.prepareAt - 1))
        assertTrue(wake.inWindow(wake.prepareAt))
        assertFalse(wake.inWindow(nine))
    }

    @Test fun shortTestAndSnoozeAreIndependent() {
        val snooze = WakePlan("snooze", nine + 300_000)
        val test = WakePlan("test", nine + 30_000)
        assertTrue(test.inWindow(nine))
        assertEquals(nine + 120_000L, snooze.prepareAt)
        assertEquals(3, setOf(test.jobId, snooze.jobId, wake.jobId).size)
        assertNotEquals(wake.name, WakePlan("test", nine).name)
        assertNotEquals(wake.name, WakePlan("wake", nine + 86400_000).name)
    }

    @Test fun retryOnlyWhileTimeRemains() {
        assertTrue(wake.canRetry(nine - 60_000))
        assertFalse(wake.canRetry(nine - 1000))
        assertFalse(wake.canRetry(nine + 1))
    }

    @Test fun rejectTruncatedOversizedOrCancelledDownloads() {
        val part = files.newFile()
        val input = byteArrayOf(1,2,3)
        for (length in listOf(0L, 4L, WakePlan.MAX_BYTES + 1)) {
            assertThrows(IllegalArgumentException::class.java) {
                wake.copy(input.inputStream(), part, length) { true }
            }
        }
        assertThrows(IllegalStateException::class.java) {
            wake.copy(input.inputStream(), part, 3L) { false }
        }
    }

    @Test fun acceptsCompleteOrChunkedDownloads() {
        val data = ByteArray(100_000) { it.toByte() }
        for (length in listOf(data.size.toLong(), -1L)) {
            val part = files.newFile()
            wake.copy(data.inputStream(), part, length) { true }
            assertArrayEquals(data, part.readBytes())
        }
    }
}
