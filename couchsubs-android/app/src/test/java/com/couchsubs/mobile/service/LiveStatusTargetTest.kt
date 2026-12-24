// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveStatusTargetTest {
    /** Çeviri sürerken hedef telefona dönünce TV'yi bekleyen notlar kalkar, oturumun kalanı değişmez. */
    @Test
    fun switchingToThePhoneDropsOnlyTheTvNotes() {
        val live = LiveStatus(running = true, streaming = true, connectedTvs = 0, tvReconnecting = true, tvWaitingLong = true,
            testTvNotConnected = true, lgDevModeExpired = true, sourceSwitchLoop = true, tvLostWhileAway = true, current = "Merhaba")
        assertEquals(LiveStatus(running = true, streaming = true, current = "Merhaba"), live.withoutTvNotes())
    }

    /** Android 13'ten önce izin penceresi yoktur; sonrasında yalnız verilmemişse sorulur. */
    @Test
    fun notificationPermissionIsAskedOnlyWhereTheSystemCanAsk() {
        assertFalse(NotificationAccess.shouldAsk(32, granted = false))
        assertTrue(NotificationAccess.shouldAsk(33, granted = false))
        assertFalse(NotificationAccess.shouldAsk(33, granted = true))
    }
}
