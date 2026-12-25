// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Ekran yazısı çevirisinin takibi ([ScreenPresence]): özgün yazı kalkınca çeviri aynı karede kalkar, titreme yok. Ortak deneme
 * dosyası fixtures/screen-presence.json (Mac ScreenPresenceTests.swift ve Windows ScreenPresenceTests.cs aynı vakalar).
 */
class ScreenPresenceTest {
    private fun item(source: String, tracked: Boolean, left: Double = 0.1) = ScreenTranslation.Item(
        source = source, translation = "TR $source", box = TextBox(left, 0.1, left + 0.2, 0.15), lineHeight = 0.04,
        surface = TextSurface("#1E1E1E", "#E6E6E6"), look = TextLook(false, false, "left", true), bubble = !tracked,
    )

    @Test
    fun sharedPresenceVectors() {
        val cases = JSONObject(Fixtures.text("screen-presence.json")).getJSONArray("cases")
        for (c in 0 until cases.length()) {
            val vector = cases.getJSONObject(c)
            val name = vector.getString("name")
            val entries = vector.getJSONArray("items")
            val items = (0 until entries.length()).map { i ->
                val entry = entries.getJSONObject(i)
                item(entry.getString("source"), entry.getBoolean("tracked"), 0.1 + 0.25 * i)
            }
            val presence = ScreenPresence()
            val oneShot = vector.optInt("oneShot", 0)
            val frames = vector.getJSONArray("frames")
            for (f in 0 until frames.length()) {
                val frame = frames.getJSONObject(f)
                val patches = frame.getJSONArray("patches")
                val got = presence.visible(items, oneShot, frame.getLong("t")) { box ->
                    val patch = patches.opt(items.indexOfFirst { it.box == box })
                    (patch as? JSONArray)?.let { array -> (0 until array.length()).map { array.getInt(it) } }
                }
                val expect = frame.getJSONArray("expect").let { array -> (0 until array.length()).map { array.getBoolean(it) } }
                assertEquals("$name #$f", expect, got)
            }
        }
    }

    private val text = (0 until ScreenPresence.COLS * ScreenPresence.ROWS).map { if (it % 5 == 0) 230 else 30 }
    private val other = (0 until ScreenPresence.COLS * ScreenPresence.ROWS).map { if (it % 7 < 2) 230 else 30 }
    private val flat = List(ScreenPresence.COLS * ScreenPresence.ROWS) { 30 }

    /**
     * Sunucu: "Ekranı çevir" öğeleri tek öğenin izi kaçınca kalkmaz (çoğu yerinde); çoğunluk 1 sn bozuk kalınca bozuk olanlar
     * aynı karede düşer, geri gelince döner (CS-K8SY6V). Günlük satırı nedeni taşır (Mac/Windows ile aynı vaka). Kareler 5/sn.
     */
    @Test
    fun serverDropsScreenTranslationsOnlyWithTheMajority() {
        val lines = mutableListOf<String>()
        val server = SubtitleServer(0)
        server.presenceDrops = DropLog(sink = { lines.add(it) })
        val events = mutableListOf<List<ScreenTranslation.Item>>()
        server.onEvent = { event -> if (event is SubtitleEvent.Screen) events.add(event.items) }
        val items = listOf(item("MAP", true), item("BRIEF", true, 0.4), item("EXIT", true, 0.7))
        var time = 0L
        fun frame(patch: (TextBox) -> List<Int>?) {
            server.observe(time, patch)
            time += 200
        }
        server.sendScreen(items, 10_000)
        frame { text }
        assertEquals(1, events.size)
        // Yalnız MAP'in izi kaçtı (karanlıkta düz): kalmaz.
        repeat(8) { frame { box -> if (box.left < 0.3) flat else text } }
        assertEquals(1, events.size)
        // MAP ve BRIEF bozuk: 0,8 sn'de hâlâ yerinde, 1 sn'de ikisi birlikte kalkar.
        repeat(4) { frame { box -> if (box.left < 0.6) other else text } }
        assertEquals(1, events.size)
        frame { box -> if (box.left < 0.6) other else text }
        assertEquals(listOf("EXIT"), events.last().map { it.source })
        assertTrue(lines.toString(), lines.any { it.contains("çoğunluk 2/3, 1000 ms, 5 kare; ilinti") && it.contains("iz sapması") })
        // Aynı çeviriler yeniden gönderilse de kalkan öğe dönmez; yazı geri gelince döner.
        server.sendScreen(items, 10_000)
        assertEquals(listOf("EXIT"), events.last().map { it.source })
        frame { text }
        frame { text }
        assertEquals(listOf("MAP", "BRIEF", "EXIT"), events.last().map { it.source })
    }

    /** Bütün "Ekranı çevir" öğeleri kalkınca çeviri biter: [SubtitleServer.onScreenGone] bir kez, eski çeviri dönmez (CS-K8SY6V). */
    @Test
    fun serverEndsScreenTranslationWhenEveryItemLeft() {
        val server = SubtitleServer(0)
        val events = mutableListOf<List<ScreenTranslation.Item>>()
        var gone = 0
        server.onEvent = { event -> if (event is SubtitleEvent.Screen) events.add(event.items) }
        server.onScreenGone = { gone++ }
        server.sendScreen(listOf(item("MAP", true), item("BRIEF", true, 0.4)), 10_000)
        server.observe(0L) { text }
        for (step in 1..5) server.observe(step * 200L) { other }
        assertEquals(emptyList<ScreenTranslation.Item>(), events.last())
        assertEquals(1, gone)
        for (step in 6..9) server.observe(step * 200L) { text }
        assertEquals(emptyList<ScreenTranslation.Item>(), events.last())
        assertEquals(1, gone)
    }

    /**
     * Sunucu her karede çağrılıyor: 20 kare/sn akışta da "Ekranı çevir" öğeleri 1 sn bozuk kalmadan kalkmaz (5 kare 0,25 sn
     * ediyordu, CS-5NXRMB); 5 kare/sn akışta aynı anda kalkar (Mac/Windows ile aynı vaka).
     */
    @Test
    fun serverKeepsScreenTranslationForOneSecondAtAnyFrameRate() {
        for (fps in listOf(20, 5)) {
            val server = SubtitleServer(0)
            val events = mutableListOf<List<ScreenTranslation.Item>>()
            server.onEvent = { event -> if (event is SubtitleEvent.Screen) events.add(event.items) }
            server.sendScreen(listOf(item("MAP", true)), 10_000)
            server.observe(0L) { text }
            val step = 1000L / fps
            var time = step
            while (time < 1000) {
                server.observe(time) { other }
                time += step
            }
            assertEquals("$fps kare/sn: 1 sn dolmadan kalktı", 1, events.size)
            server.observe(1000L) { other }
            assertEquals("$fps kare/sn: 1 sn'de kalkmadı", emptyList<ScreenTranslation.Item>(), events.last())
        }
    }

    @Test
    fun noteFormat() {
        assertEquals(
            "çoğunluk 2/3, 1000 ms, 5 kare; ilinti 0,12, iz sapması 3,4",
            ScreenPresence.note("çoğunluk 2/3, 1000 ms, 5 kare", 0.123, 3.44),
        )
        assertEquals("ilinti yok, iz sapması 0,0", ScreenPresence.note(null, null, 0.0))
    }

    /** Hücrenin izi ortalamadır: orta pikseli ıskalayan ince yazı da izde görünür (Windows aynı; önceden orta piksel). */
    @Test
    fun cellAveragesTheWholeCell() {
        val value = ScreenPresence.cell(0.0, 0.0, 10.0, 4.0, 100, 100) { x, _ -> if (x == 0) 230 else 30 }
        assertTrue("$value", value in 40..60)
    }

    /**
     * #1182: "Çevirileri kaldır"a basıldı, takip o sırada değişikliği hesaplamıştı. Kaldırılan çeviri takipten yeniden
     * gönderilmez (TV'de ve telefonda geri çiziliyordu); telefon düğmesi de kaldırılmış hâlde kalır.
     */
    @Test
    fun clearedTranslationIsNotRedrawnByPresence() {
        val server = SubtitleServer(0)
        val events = mutableListOf<SubtitleEvent>()
        server.onEvent = { event -> events.add(event) }
        val items = listOf(item("MAP", true), item("BRIEF", true, 0.4))
        server.sendScreen(items, 10_000)
        val text = (0 until ScreenPresence.COLS * ScreenPresence.ROWS).map { if (it % 5 == 0) 230 else 30 }
        val flat = List(text.size) { 30 }
        server.observe(0L) { text }
        // Takip bu karede MAP'in kalktığını görürken kullanıcı çeviriyi kaldırıyor.
        server.observe(200L) { box ->
            if (box.left < 0.3) {
                server.clearScreen()
                flat
            } else text
        }
        assertEquals(SubtitleEvent.ScreenCleared, events.last())
        server.observe(400L) { text }
        server.observe(600L) { text }
        assertEquals(SubtitleEvent.ScreenCleared, events.last())

        var status = com.couchsubs.mobile.service.LiveStatus(screenState = com.couchsubs.mobile.service.LiveStatus.ScreenState.IDLE)
        status = status.phoneEvent(SubtitleEvent.Screen(items, 10_000))
        assertEquals(com.couchsubs.mobile.service.LiveStatus.ScreenState.IDLE, status.screenState)
        assertEquals(emptyList<ScreenTranslation.Item>(), status.screen)
        status = status.copy(screenState = com.couchsubs.mobile.service.LiveStatus.ScreenState.WORKING)
            .phoneEvent(SubtitleEvent.Screen(items, 10_000))
        assertEquals(com.couchsubs.mobile.service.LiveStatus.ScreenState.SHOWN, status.screenState)
    }

    /**
     * Ek alan yolu ([SubtitleServer.sendRegion]): takip kararını verdikten sonra, olayı göndermeden önce alan kaldırılırsa eski
     * çeviri yeniden gönderilmez (#1385: kitap kapandıktan sonra çeviri dakikalarca TV'de kaldı; gönderici onu 5 sn'de bir
     * `keep` ile yeniliyordu, TV'nin 15 sn'lik ömrü hiç dolmuyordu). Mac ve Windows aynı vaka.
     */
    @Test
    fun clearedRegionIsNotRedrawnByPresence() {
        val server = SubtitleServer(0)
        val events = mutableListOf<SubtitleEvent>()
        server.onEvent = { event -> events.add(event) }
        var clear = {}
        server.presenceDrops = DropLog(sink = { clear() })
        val items = listOf(item("MAP", true), item("BRIEF", true, 0.4))
        fun send(blocks: List<ScreenTranslation.Item>) =
            server.sendRegion("auto-1", blocks.joinToString("\n") { it.translation }, blocks[0].box, 0.04, null, blocks)
        send(items)
        server.observe(0L) { text }
        assertEquals(1, server.liveRegionCount)
        // Takip MAP'in kalktığını gördü; olayı göndermeden önce ekran yazısı izleyicisi (başka iş parçacığı) alanı kaldırdı.
        clear = { server.sendRegion("auto-1", "", null, null) }
        server.observe(200L) { box -> if (box.left < 0.3) flat else text }
        assertEquals(0, server.liveRegionCount)
        assertEquals("", (events.last() as SubtitleEvent.Region).text)
        // Bütün alanlar kaldırılırsa da aynı.
        clear = {}
        send(items.map { it.copy(source = "2 " + it.source) })
        server.observe(400L) { text }
        clear = { server.clearRegions() }
        server.observe(600L) { box -> if (box.left < 0.3) flat else text }
        assertEquals(0, server.liveRegionCount)
        assertEquals(SubtitleEvent.RegionsCleared, events.last())
        // Alan arada yeni çeviriyle gönderildiyse eskisi onun yerine geçmez.
        clear = {}
        send(items.map { it.copy(source = "3 " + it.source) })
        server.observe(800L) { text }
        val fresh = listOf(item("EXIT", true, 0.7))
        clear = { send(fresh) }
        server.observe(1000L) { box -> if (box.left < 0.3) flat else text }
        assertEquals("TR EXIT", (events.last() as SubtitleEvent.Region).text)
    }
}
