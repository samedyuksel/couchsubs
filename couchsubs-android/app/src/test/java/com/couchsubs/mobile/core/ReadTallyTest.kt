// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import com.couchsubs.mobile.translation.DiagnosticThrottle
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Otomatik alanın "yazı okunmadı" ret satırı ([ReadTally], #1774): okunan satır sayısı, her süzgecin attığı satır ve ilk
 * iki atılan satır; aynı alan + aynı sayılar 15 sn'de bir. Ortak deneme dosyası fixtures/read-tally.json
 * (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac ReadTallyTests.swift ve Windows ReadTallyTests.cs aynı dosyayı okur).
 */
class ReadTallyTest {
    private fun vectors() = JSONObject(Fixtures.text("read-tally.json"))

    @Test
    fun sharedSummaries() {
        val cases = vectors().getJSONArray("summaries")
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val tally = ReadTally(case.getInt("read"))
            val drops = case.getJSONArray("drops")
            for (j in 0 until drops.length()) {
                val drop = drops.getJSONObject(j)
                tally.drop(drop.getString("filter"), drop.getString("text"))
            }
            assertEquals(case.getString("name"), case.getString("expected"), tally.summary)
        }
    }

    @Test
    fun sharedThrottle() {
        val log = ReadTally.Log()
        val events = vectors().getJSONArray("throttle")
        for (i in 0 until events.length()) {
            val e = events.getJSONObject(i)
            assertEquals("olay $i", e.getBoolean("due"), log.due(e.getString("area"), e.getString("counts"), e.getLong("at")))
        }
    }

    /** Bütün satırları süzgeçlerde atılan otomatik alan: anahtar boş, döküm hangi süzgecin attığını söyler. */
    @Test
    fun candidateCountsWhatTheFiltersDropped() {
        val reading = Reading(listOf(
            TextLine("--", TextBox(0.1, 0.1, 0.2, 0.15)),
            TextLine("12:00 pm", TextBox(0.1, 0.3, 0.3, 0.35)),
        ))
        val candidate = RegionWatcher.candidate(reading, CropRegion(0.2, 0.8, 0.2, 0.8), auto = true)
        assertTrue(candidate.key.isEmpty())
        assertEquals(2, candidate.tally.read)
        assertTrue(candidate.tally.summary, candidate.tally.summary.startsWith("okunan 2: "))
    }

    /** Kalıcı günlükte ret dökümü aynı alanın başka retleriyle seyreltilmez (kendi seyreltmesi var). */
    @Test
    fun persistentLogKeepsTheTally() {
        val throttle = DiagnosticThrottle()
        val head = "düşen satır [RegionWatcher] Ekran yazısı 1: otomatik alan çevrilmedi, "
        assertTrue(throttle.accept(head + "gürültü ya da kısa yazı: Map", 0) != null)
        assertEquals(head + "yazı okunmadı (okunan 3: sözcük değil 3)", throttle.accept(head + "yazı okunmadı (okunan 3: sözcük değil 3)", 10))
    }
}
