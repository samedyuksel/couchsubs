// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.remoteplay.ConsoleKind
import com.couchsubs.mobile.remoteplay.RegistrationException
import com.couchsubs.mobile.remoteplay.RegistrationFailure
import com.couchsubs.mobile.settings.ConsolePlatform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** Eşleme ve giriş hataları nedeni ve sonraki adımı söyler; kütüphanenin ham iletisi ekrana çıkmaz (iPhone PhoneError ile aynı). */
class PairingTextTest {
    private fun strings(folder: String): Map<String, String> {
        val file = listOf("src/main/res/$folder/strings.xml", "app/src/main/res/$folder/strings.xml").map(::File).first { it.exists() }
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
        return (0 until nodes.length).associate { i ->
            val node = nodes.item(i)
            node.attributes.getNamedItem("name").nodeValue to node.textContent.replace("\\'", "'")
        }
    }

    private val turkish = strings("values")
    private val english = strings("values-en")

    @Test
    fun rawLibraryLineIsNotShown() {
        val text = turkish.getValue("regist_no_answer")
        val error = RegistrationException(RegistrationFailure.NO_ANSWER, detail = "Regist timed out waiting for search response")
        assertEquals(text, error.shown(text))
        // Konsolun bildirdiği tanınmayan nedenin yalnız kodu kalır.
        val unknown = RegistrationException(RegistrationFailure.FAILED, reason = 0x80108b77.toInt(), detail = "Regist received status 403")
        assertEquals("Kod kabul edilmedi. (80108b77)", unknown.shown("Kod kabul edilmedi."))
        // PS4'te konsolun adı uyarlanır.
        assertTrue(RegistrationException(RegistrationFailure.NO_ANSWER, console = ConsoleKind.PS4).shown(text).startsWith("PS4 yanıt vermedi."))
    }

    @Test
    fun everyFailureTellsWhatToDoNext() {
        val names = listOf("regist_wrong_account", "regist_wrong_code", "regist_in_use", "regist_version", "regist_crashed", "regist_bad_address",
            "regist_no_answer", "regist_no_reply", "regist_pairing_closed", "regist_connect_failed", "regist_no_free_port", "regist_failed",
            "psn_error_timeout", "psn_error_no_code", "psn_error_refused", "psn_error_rate_limited", "psn_error_http", "psn_error_bad_response",
            "phase_asleep", "phase_not_found", "error_native", "error_port", "error_not_paired")
        for (texts in listOf(turkish, english)) for (name in names)
            assertTrue("$name: ${texts.getValue(name)}", Regex("[.!] \\p{Lu}").containsMatchIn(texts.getValue(name)))
        assertTrue(turkish.getValue("regist_version").contains("CouchSubs'ı güncelleyip"))
        assertTrue(english.getValue("regist_version").contains("Update CouchSubs"))
    }

    /** Türkçe PS5 menüsünün adı "Uzaktan Oynama › Cihazı Eşleştir"; "Ayarlar › Konsol" diye bir sayfa yok. */
    @Test
    fun menuPathsMatchTheScreens() {
        val path = "Ayarlar › Sistem › Uzaktan Oynama › Cihazı Eşleştir"
        assertTrue(turkish.getValue("pair_body").contains(path))
        assertTrue(turkish.getValue("regist_pairing_closed").contains(path))
        assertFalse(turkish.values.any { "Cihazı Eşle'yi" in it })
        for (texts in listOf(turkish, english)) assertFalse(texts.values.any { "> Konsol" in it || "> Console" in it })
    }

    @Test
    fun changingTheConsoleTypeStopsOnlyARealSession() {
        val ps = ConsolePlatform.PLAYSTATION
        val xbox = ConsolePlatform.XBOX
        assertTrue(platformChangeStops(running = true, demo = false, current = ps, chosen = xbox))
        assertFalse(platformChangeStops(running = true, demo = false, current = xbox, chosen = xbox))
        assertFalse(platformChangeStops(running = false, demo = false, current = ps, chosen = xbox))
        assertFalse(platformChangeStops(running = true, demo = true, current = ps, chosen = xbox))
    }
}
