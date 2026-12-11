// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Kartın açıklama satırı solundaki harita yazısıyla tek satır okununca ([MissionCard.clipped], CS-J2BUG2). Ortak deneme
 * dosyası fixtures/mission-card-clip.json (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac MissionCardClipTests.swift
 * ve Windows MissionCardClipTests.cs aynı dosyayı okur).
 */
class MissionCardClipTest {
    private fun box(b: JSONArray) = TextBox(b.getDouble(0), b.getDouble(1), b.getDouble(2), b.getDouble(3))

    @Test
    fun sharedVectors() {
        val cases = JSONObject(Fixtures.text("mission-card-clip.json")).getJSONArray("cases")
        for (c in 0 until cases.length()) {
            val case = cases.getJSONObject(c)
            val name = case.getString("name")
            val list = case.getJSONArray("lines")
            val lines = (0 until list.length()).map { i ->
                val line = list.getJSONObject(i)
                val words = line.optJSONArray("words")?.let { w ->
                    (0 until w.length()).map { TextWord(w.getJSONObject(it).getString("text"), box(w.getJSONObject(it).getJSONArray("box"))) }
                }
                TextLine(line.getString("text"), box(line.getJSONArray("box")), words)
            }
            val cards = MissionCard.find(lines)
            assertEquals(name, 1, cards.size)
            val card = cards[0]
            assertEquals(name, case.getString("title"), card.title.joinToString(" ") { lines[it].text })
            val groups = MissionCard.groups(card, lines)
            assertEquals(name, 2, groups.size)
            assertEquals(name, case.getString("body"), groups[1].paragraphs.joinToString(" "))
            assertTrue(name, groups[1].box.left >= case.getDouble("bodyLeft"))
            val trace = MissionCard.trace(lines, cards, groups) ?: ""
            assertFalse(name, trace.contains("- \"VCI guarded"))
        }
    }

    @Test
    fun clipNeedsAlignedRemainder() {
        val line = TextLine("VCI Little Haiti", TextBox(0.49, 0.53, 0.64, 0.552), listOf(
            TextWord("VCI", TextBox(0.49, 0.53, 0.52, 0.552)),
            TextWord("Little", TextBox(0.524, 0.53, 0.566, 0.552)),
            TextWord("Haiti", TextBox(0.572, 0.53, 0.64, 0.552)),
        ))
        assertNull(MissionCard.clipped(line, 0.548, 0.011))
        assertEquals("Little Haiti", MissionCard.clipped(line, 0.524, 0.011)?.text)
    }
}
