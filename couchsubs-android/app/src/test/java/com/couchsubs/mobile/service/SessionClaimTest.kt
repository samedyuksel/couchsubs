// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Hızlı Durdur → Başlat: geç kalan eski oturum yeni oturumun paylaşılan nesnelerine dokunmaz. */
class SessionClaimTest {
    @Test
    fun lateReleaseOfTheOldSessionLeavesTheNewOneAlone() {
        val claim = SessionClaim()
        val old = Any()
        val new = Any()
        val log = mutableListOf<String>()
        claim.take(old)
        assertTrue(claim.use(old) { log += "eski kuruldu" })
        claim.take(new)
        assertTrue(claim.use(new) { log += "yeni kuruldu" })
        assertFalse(claim.use(old) { log += "eski yazdı" })
        assertFalse(claim.release(old) { log += "eski bıraktı" })
        assertEquals(listOf("eski kuruldu", "yeni kuruldu"), log)
        assertTrue(claim.release(new) { log += "yeni bıraktı" })
        // Bırakılan ikinci kez bırakılmaz (onDestroy ve kurulum iş parçacığı).
        assertFalse(claim.release(new) { log += "yeniden" })
        assertEquals("yeni bıraktı", log.last())
    }
}
