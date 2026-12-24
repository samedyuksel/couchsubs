// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Ortak havuza yalnız İngilizce oyunun paketlerde olmayan satırı gider (Mac, iPhone ve Windows ile aynı). */
class LinePoolWantsTest {
    @Test
    fun onlyEnglishLinesMissingFromEveryPackAreOffered() {
        // Paketler açık: satır zaten paketlerde arandı ve bulunamadı.
        assertTrue(LinePool.wants("en", packsUsed = true) { error("yeniden aranmaz") })
        // Paketler kapalı: önce paketlerde aranır.
        assertTrue(LinePool.wants("en", packsUsed = false) { false })
        assertFalse(LinePool.wants("en", packsUsed = false) { true })
        // İngilizce olmayan oyun: hiç bakılmaz, gönderilmez.
        assertFalse(LinePool.wants("ja", packsUsed = true) { error("aranmaz") })
        assertFalse(LinePool.wants("ja", packsUsed = false) { error("aranmaz") })
    }
}
