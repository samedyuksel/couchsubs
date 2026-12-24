// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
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

    /** Paketler kapalıyken havuz kitaplığı açtırmaz; bellek yetmediyse "pakette yok" sonucuna güvenilmez. */
    @Test
    fun theLibraryIsOpenOnlyAfterItsPacksAreInMemory() {
        val name = "pack-fuzzy.json.gz"
        var reads = 0
        val library = GamePackLibrary({ listOf(name to { reads++; Fixtures.bytes(name) }) }, null)
        assertFalse(library.isOpen)
        assertEquals(0, reads)
        library.warmUp()
        assertTrue(library.isOpen)

        val short = GamePackLibrary({ listOf(name to { throw OutOfMemoryError("test") }) }, null)
        assertThrows(OutOfMemoryError::class.java) { short.warmUp() }
        assertNull(short.find("Let's go."))
        assertFalse(short.isOpen)
    }
}
