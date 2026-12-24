// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Kartta/menüde bir parça çevrilemeyince paketten ve sözlükten gelenler çizilir, çevrilemeyenin İngilizcesi örtülmez;
 * eksik parça artan aralıkla yeniden istenir (Mac/iPhone: RegionPartialTests.swift, Windows: RegionPartialTests.cs).
 */
class RegionPartialTest {
    /** Parçaları tek tek çeviren motor (DeepL, cihazdaki çeviri). */
    private class Translator : TextTranslator {
        val calls: MutableList<String> = Collections.synchronizedList(mutableListOf())
        /** Bu yazılar çevrilemez; null ise hiçbiri. */
        @Volatile var fails: ((String) -> Boolean)? = null
        @Volatile var hangs = false
        override fun translate(text: String): String {
            calls.add(text)
            if (hangs) Thread.sleep(30_000)
            if (fails?.invoke(text) == true) throw IllegalStateException("motor kapalı")
            return "TR: $text"
        }
        override fun translateParts(texts: List<String>, arrived: (Int, String) -> Unit): Exception? =
            TranslationParts.oneByOne(this, texts, arrived)
    }

    private class Server : RegionSender {
        /** Her gönderimde çizilen blokların çevirisi. */
        val drawn = mutableListOf<List<String>>()
        override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) = sendRegion(id, text, box, lineHeight, null, null)
        override fun sendRegion(
            id: String, text: String, box: TextBox?, lineHeight: Double?, icons: List<IconPlacement>?,
            blocks: List<ScreenTranslation.Item>?,
        ) {
            drawn.add(blocks.orEmpty().map { it.translation })
        }
        override fun clearRegions() {}
    }

    private val own = ExtraArea(id = "q", name = "Quest", region = ExtraAreaPreset.QUEST.region)
    private val auto = ExtraArea("auto-1", ScreenTextDetector.NAME, CropRegion(top = 0.02, bottom = 0.4, left = 0.02, right = 0.4), auto = true)

    /** Üst satır pakette, alt satır değil. */
    private val card = Reading(listOf(TextLine("Go to the barn", TextBox(0.1, 0.1, 0.6, 0.2)),
                                      TextLine("Find the blacksmith", TextBox(0.1, 0.6, 0.7, 0.7))))
    private var time = 0L
    private var translator = Translator()
    private var server = Server()

    private fun watcher(pack: Boolean = true): RegionWatcher {
        time = 0
        translator = Translator()
        server = Server()
        return RegionWatcher({ card }, translator, server, clock = { time }).also { watcher ->
            if (pack) watcher.packLookup = { if (it == "Go to the barn") PackMatch("Ahıra git") else null }
        }
    }

    private fun pass(watcher: RegionWatcher, area: ExtraArea, count: Int = 1) = repeat(count) {
        val signature = ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { 10 }
        watcher.pass(setOf(area.id), listOf(area to RegionWatcher.Crop(Unit, signature)))
    }

    @Test
    fun retryDelayGrowsToOneMinute() {
        assertEquals(listOf(5_000L, 10_000L, 20_000L, 40_000L, 60_000L, 60_000L, 60_000L), (1..7).map(RegionWatcher::partialRetry))
    }

    @Test
    fun readyPartsAreDrawnAndTheMissingOneIsRetriedWithBackoff() {
        for (area in listOf(own, auto)) {
            val watcher = watcher()
            translator.fails = { true }
            val logs = mutableListOf<String>()
            watcher.onLog = { logs.add(it) }
            pass(watcher, area, 2)
            assertEquals(area.id, listOf(listOf("Ahıra git")), server.drawn)
            assertEquals(area.id, listOf("Find the blacksmith"), translator.calls)
            assertEquals(area.id, 1, logs.count { "1 parça çevrilemedi" in it })
            // Beş dakika boyunca motor kapalı: istek 5, 15, 35, 75, 135, 195, 255. saniyelerde, kart yeniden gönderilmez.
            val asked = mutableListOf<Long>()
            while (time < 300_000) {
                time += 1_000
                val before = translator.calls.size
                pass(watcher, area)
                if (translator.calls.size > before) asked.add(time / 1_000)
            }
            assertEquals(area.id, listOf(5L, 15, 35, 75, 135, 195, 255), asked)
            assertEquals(area.id, listOf(listOf("Ahıra git")), server.drawn)
            // Motor düzelince ilk denemede kart tamamlanır, sonra yeniden sorulmaz.
            translator.fails = null
            val before = translator.calls.size
            repeat(90) {
                time += 1_000
                pass(watcher, area)
            }
            assertEquals(area.id, before + 1, translator.calls.size)
            assertEquals(area.id, listOf(listOf("Ahıra git"), listOf("Ahıra git", "TR: Find the blacksmith")), server.drawn)
        }
    }

    /** Motorun çevirdiği parça da korunur; yeniden denemede yalnız eksik parça istenir. */
    @Test
    fun partsFromTheEngineAreKept() {
        for (area in listOf(own, auto)) {
            val watcher = watcher(pack = false)
            translator.fails = { it == "Find the blacksmith" }
            pass(watcher, area, 2)
            assertEquals(area.id, listOf(listOf("TR: Go to the barn")), server.drawn)
            translator.fails = null
            time += 5_000
            pass(watcher, area)
            assertEquals(area.id, listOf("TR: Go to the barn", "TR: Find the blacksmith"), server.drawn.last())
            assertEquals(area.id, listOf("Go to the barn", "Find the blacksmith", "Find the blacksmith"), translator.calls)
        }
    }

    /** Hazır parçası olmayan kart eskisi gibi: hiçbir şey çizilmez, her turda yeniden denenir. */
    @Test
    fun cardWithoutReadyPartsKeepsTheOldBehaviour() {
        val watcher = watcher(pack = false)
        translator.fails = { true }
        pass(watcher, own, 4)
        assertTrue(server.drawn.isEmpty())
        assertTrue(translator.calls.size >= 3)
        translator.fails = null
        pass(watcher, own)
        assertEquals(listOf(listOf("TR: Go to the barn", "TR: Find the blacksmith")), server.drawn)
    }

    /** Süresinde yanıt vermeyen motor da hazır parçaları bekletmez. */
    @Test
    fun timeoutDrawsReadyParts() {
        val watcher = watcher()
        translator.hangs = true
        watcher.translationTimeoutMs = 100
        // Çeviri ayrı iş parçacığında başlar (önceden isteme); süre dolunca iptal edilir.
        pass(watcher, own, 2)
        assertEquals(listOf(listOf("Ahıra git")), server.drawn)
        translator.hangs = false
        time += 5_000
        pass(watcher, own)
        assertEquals(listOf("Ahıra git", "TR: Find the blacksmith"), server.drawn.last())
    }
}
