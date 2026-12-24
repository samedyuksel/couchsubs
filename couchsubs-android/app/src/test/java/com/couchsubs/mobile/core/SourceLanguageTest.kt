// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Oyunun dili İngilizce değilken İngilizceye özgü okuma kuralları (harf onarımı, "bozuk okuma" bekletmesi ve atması,
 * okunurluk) uygulanmaz: Fransızca "rien" "men" oluyor, Japonca "うん。" atılıyor, aksanlı her satır 0,8 sn bekliyordu.
 * Satırlar ortak deneme dosyasından (fixtures/source-language.json, core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac
 * SourceLanguageTests.swift ve Windows SourceLanguageTests.cs aynı dosyayı okur).
 */
class SourceLanguageTest {
    private class Line(val language: String, val source: String, val asked: String)

    private val vectors = JSONObject(Fixtures.text("source-language.json"))
    private val lines = objects(vectors.getJSONArray("lines")).map { Line(it.getString("language"), it.getString("source"), it.getString("asked")) }

    private fun objects(array: JSONArray): List<JSONObject> = List(array.length()) { array.getJSONObject(it) }

    @Test
    fun englishRulesDoNotTouchOtherLanguages() {
        assertEquals(setOf("fr", "es", "de", "ja"), lines.map { it.language }.toSet())
        for (line in lines) {
            assertEquals(line.source, OcrLetters.repair(line.source, english = false))
            assertFalse(line.source, Rereads.looksMisread(line.source, english = false))
            assertFalse(line.source, Rereads.discards(line.source, english = false))
        }
        assertEquals("Je ne vois men.", OcrLetters.repair("Je ne vois rien."))
        val misread = vectors.getJSONArray("misread")
        for (text in List(misread.length()) { misread.getString(it) }) {
            assertTrue(text, Rereads.looksMisread(text))
            assertFalse(text, Rereads.looksMisread(text, english = false))
        }
    }

    /** Tek başına gelen satır hatta bozulmadan, kaybolmadan ve bozuk okuma beklemesi (0,8 sn) olmadan çevirmene gider. */
    @Test
    fun linesReachTheTranslatorUnchangedAndInTime() {
        for (line in lines) {
            val (asked, wait) = requested(listOf(line.source), line.language, frames = 8, step = 100)
            assertEquals(line.source, listOf(line.asked), asked)
            assertTrue("${line.source}: $wait ms", wait != null && wait <= 500)
        }
    }

    /** Hızlı konuşmada (satır başına 0,6 sn) hiçbir satır, yerine yenisi gelince atılmaz. */
    @Test
    fun quickLinesAreNotLost() {
        for ((language, group) in lines.groupBy { it.language }) {
            val (asked, _) = requested(group.map { it.source }, language, frames = 3, step = 200)
            for (line in group) assertTrue("$language: ${line.source}", asked.any { line.asked in it })
        }
    }

    /** İngilizce oyunda onarım sürer (varsayılan dil de İngilizcedir). */
    @Test
    fun englishIsStillRepaired() {
        for (line in objects(vectors.getJSONArray("english"))) {
            for (language in listOf("en", null)) {
                val (asked, _) = requested(listOf(line.getString("source")), language, frames = 12, step = 100)
                assertEquals(listOf(line.getString("asked")), asked)
            }
        }
    }

    /** Ekran yazısında kısa sözcük "anlamsız kırıntı" ([StrayWord], İngilizce sözcük listesi) sayılıp çevrilmeden kalmaz. */
    @Test
    fun shortScreenTextIsTranslatedInOtherLanguages() {
        val area = ExtraArea(id = "q", name = "Quest", region = ExtraAreaPreset.QUEST.region)
        val sender = object : RegionSender {
            override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) {}
            override fun clearRegions() {}
        }
        for ((language, asked) in listOf("fr" to listOf("Clés"), "en" to emptyList())) {
            val requested = Collections.synchronizedList(mutableListOf<String>())
            val reading = Reading(listOf(TextLine("Clés", TextBox(0.1, 0.2, 0.9, 0.3))))
            val watcher = RegionWatcher({ reading }, { requested.add(it); "TR: $it" }, sender, sourceLanguage = language)
            val signature = ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { 10 }
            repeat(2) { watcher.pass(setOf(area.id), listOf(area to RegionWatcher.Crop(Unit, signature))) }
            assertEquals(asked, requested)
        }
    }

    /** Çevirmene giden yazılar ve ilk isteğe kadar geçen süre (ms). */
    private fun requested(sources: List<String>, language: String?, frames: Int, step: Int): Pair<List<String>, Long?> {
        val executor = Executors.newSingleThreadExecutor()
        val requested = Collections.synchronizedList(mutableListOf<String>())
        // Kaynağa benzeyen çeviri "zaten hedef dilde" sayılıp elenmesin.
        val translator = TextTranslator { text -> requested.add(text); "<" + text.reversed() + ">" }
        val sender = object : SubtitleSender {
            override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) {}
            override fun clear() {}
        }
        var time = 1000L
        var first: Long? = null
        val pipeline = (if (language == null) SubtitlePipeline(translator, sender, { time }, executor)
            else SubtitlePipeline(translator, sender, { time }, executor, sourceLanguage = language)).also { it.holdReadings = true }
        try {
            for (text in sources + "") {
                val width = minOf(0.6, 0.012 * text.length)
                val reading = if (text.isEmpty()) Reading.Empty
                    else Reading(listOf(TextLine(text, TextBox(0.5 - width / 2, 0.45, 0.5 + width / 2, 0.75), confidence = 0.95f)))
                repeat(if (text.isEmpty()) 6 else frames) {
                    pipeline.process(reading, CropRegion().box)
                    executor.submit {}.get(5, TimeUnit.SECONDS)
                    if (first == null && requested.isNotEmpty()) first = time - 1000
                    time += step
                }
            }
            return requested.toList() to first
        } finally {
            executor.shutdownNow()
        }
    }
}
