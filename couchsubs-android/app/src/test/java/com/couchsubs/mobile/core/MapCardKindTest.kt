// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Harita açıkken kartın başlıksız okunan açıklaması görevdir ([ScreenTextKind.isMapCardText], CS-8H8GWC). Ortak deneme
 * dosyası fixtures/map-card-kind.json (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac MapCardKindTests.swift ve
 * Windows MapCardKindTests.cs aynı dosyayı okur).
 */
class MapCardKindTest {
    @Test
    fun sharedVectors() {
        val root = JSONObject(Fixtures.text("map-card-kind.json"))
        // Görev fiilleri dört platformda aynı liste (CS-J2BUG2).
        val verbs = root.getJSONArray("objectiveVerbs")
        assertEquals((0 until verbs.length()).map { verbs.getString(it) }.toSet(), ScreenTextKind.OBJECTIVE_VERBS)
        val cases = root.getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val list = case.getJSONArray("paragraphs")
            val paragraphs = (0 until list.length()).map { list.getString(it) }
            val b = case.getJSONArray("box")
            val box = TextBox(b.getDouble(0), b.getDouble(1), b.getDouble(2), b.getDouble(3))
            assertEquals(case.getString("name"), ScreenTextKind.valueOf(case.getString("expected")),
                ScreenTextKind.ofParagraphs(paragraphs, box, case.getBoolean("map")))
        }
    }
}
