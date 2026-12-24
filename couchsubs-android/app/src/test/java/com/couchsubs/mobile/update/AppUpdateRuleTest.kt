// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.update

import com.google.android.play.core.install.model.UpdateAvailability
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Uygulama Sürümü" satırı: durum yalnız Play'den kurulmuş yayın derlemesinde ve yalnız Play'in yanıtından gelir. */
class AppUpdateRuleTest {
    @Test fun `yalniz Playden kurulmus yayin derlemesi sorar`() {
        assertTrue(AppUpdateRule.asks("com.android.vending", debug = false))
        assertFalse(AppUpdateRule.asks("com.android.vending", debug = true))
        // Elle kurulan APK, dosya yöneticisi, başka mağaza, bilinmeyen kaynak.
        for (installer in listOf(null, "", "com.google.android.packageinstaller", "org.fdroid.fdroid", "com.sec.android.app.samsungapps"))
            assertFalse("$installer", AppUpdateRule.asks(installer, debug = false))
    }

    @Test fun `Play yaniti duruma cevrilir`() {
        assertEquals(AppUpdateState.AVAILABLE, AppUpdateRule.state(UpdateAvailability.UPDATE_AVAILABLE))
        assertEquals(AppUpdateState.AVAILABLE, AppUpdateRule.state(UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS))
        assertEquals(AppUpdateState.UP_TO_DATE, AppUpdateRule.state(UpdateAvailability.UPDATE_NOT_AVAILABLE))
        // Tanınmayan yanıt "Güncel" sayılmaz: ekranda durum yazmaz.
        assertEquals(AppUpdateState.UNKNOWN, AppUpdateRule.state(UpdateAvailability.UNKNOWN))
        assertEquals(AppUpdateState.UNKNOWN, AppUpdateRule.state(99))
    }

    @Test fun `yanit alti saat gecerli`() {
        val now = 1_000_000_000_000L
        assertTrue(AppUpdateRule.due(null, now))
        assertFalse(AppUpdateRule.due(now - 1, now))
        assertFalse(AppUpdateRule.due(now - AppUpdateRule.ASK_AGAIN_MS + 1, now))
        assertTrue(AppUpdateRule.due(now - AppUpdateRule.ASK_AGAIN_MS, now))
        // Saat geri alınmış: eski yanıt beklenmez.
        assertTrue(AppUpdateRule.due(now + 5_000, now))
    }

    @Test fun `surum adi kisa yazilir`() {
        assertEquals("beta.135", AppUpdateRule.shownVersion("0.1.0-beta.135"))
        assertEquals("1.2.0", AppUpdateRule.shownVersion("1.2.0"))
    }
}
