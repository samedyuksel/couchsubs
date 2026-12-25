// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Sahipsiz ek alan kutusu (#1385: GTA 6'da kitap kapandıktan sonra çevirisi dakikalarca TV'de kaldı). İzleyicinin bilmediği
 * kutuyu kimse kaldırmıyor, gönderici de 5 sn'de bir `keep` ile yenilediği için TV'nin 15 sn'lik ömrü hiç dolmuyordu.
 * Mac/iPhone OrphanRegionTests.swift ve Windows OrphanRegionTests.cs aynı vakalar; takip yarışı ScreenPresenceTest'te.
 */
class OrphanRegionTest {
    /** Kutuları tutan ama emniyeti ([RegionSender.retainRegions]) bilmeyen TV: kaldırmayı izleyicinin kendisi yapmalı. */
    private class Tv : RegionSender {
        val shown = sortedMapOf<String, String>()
        override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) {
            if (text.isEmpty()) shown.remove(id) else shown[id] = text
        }
        override fun clearRegions() = shown.clear()
    }

    private val auto = ExtraArea("auto-1", ScreenTextDetector.NAME, CropRegion(top = 0.0, bottom = 0.3, left = 0.0, right = 0.4), auto = true)
    private val own = ExtraArea("quest", "Quest", ExtraAreaPreset.QUEST.region)
    private val message = Reading(listOf(TextLine("Lamar has sent you a message.", TextBox(0.08, 0.18, 0.9, 0.57))))
    private fun signature(value: Int) = ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { value.toByte() }

    /** Koyu kutuda beyaz yazı çizgileri ([AutoAreaWatcherTest] ile aynı). */
    private val picture = rows { false }

    /** İki satırlık menü: [light] satırın zemini açık, yazısı koyu (seçim çubuğu); öbürleri koyu zeminde açık yazı. */
    private fun rows(light: (Int) -> Boolean): GrayFrame {
        val width = 256
        val height = 108
        return GrayFrame(ByteArray(width * height) { index ->
            val x = index % width
            val y = index / width
            val selected = light(y * 2 / height)
            val ink = y % 54 in 12..42 && y % 10 < 3 && x in 20..230 && x % 4 != 0
            (if (ink == selected) 25 else 230).toByte()
        }, width, height)
    }

    /** Çeviri beklenirken telefon açıldı (alan bırakıldı): geç gelen çeviri çizilmez. */
    @Test
    fun lateTranslationIsNotDrawnAfterThePhoneOpened() {
        val tv = Tv()
        lateinit var watcher: RegionWatcher
        var opens = true
        watcher = RegionWatcher({ message }, { if (opens) watcher.clearScreenText(); "Lamar sana bir mesaj gönderdi." }, tv)
        repeat(2) { watcher.pass(setOf(auto.id), listOf(auto to RegionWatcher.Crop(Unit, signature(1), picture))) }
        assertTrue(tv.shown.toString(), tv.shown.isEmpty())
        // Telefon açıkken alan önerilmez; kapanınca yeniden okunur ve bu kez çizilir.
        opens = false
        watcher.pass(emptySet(), emptyList())
        repeat(2) { watcher.pass(setOf(auto.id), listOf(auto to RegionWatcher.Crop(Unit, signature(1), picture))) }
        assertEquals(setOf("auto-1"), tv.shown.keys.toSet())
    }

    /** Seçim kaydında yerinde kalan satır yeni okumayı beklerken alan kalktı: kutusu da kalkar. */
    @Test
    fun keptRowsAreClearedWhenTheAreaIsDropped() {
        val tv = Tv()
        val log = mutableListOf<String>()
        val lines = listOf(TextLine("Resume the game", TextBox(0.08, 0.1, 0.9, 0.4)), TextLine("Leave the city", TextBox(0.08, 0.6, 0.9, 0.9)))
        var reading = Reading(lines)
        val watcher = RegionWatcher({ reading }, { if (it.startsWith("Resume")) "Oyunu sürdür" else "Şehirden ayrıl" }, tv)
        watcher.onLog = { synchronized(log) { log.add(it) } }
        repeat(2) { watcher.pass(setOf(own.id), listOf(own to RegionWatcher.Crop(Unit, signature(1), rows { it == 0 }))) }
        assertEquals(setOf(own.id), tv.shown.keys.toSet())
        // Seçim çubuğu ikinci satıra indi, ilk satır o karede okunamadı: çevirileri yerinde kalır, bütün okuma doğrulanacak.
        reading = Reading(lines.drop(1))
        watcher.pass(setOf(own.id), listOf(own to RegionWatcher.Crop(Unit, signature(90), rows { it == 1 })))
        assertTrue(log.toString(), log.any { it.contains("seçim kaydı") && it.contains("yerinde kaldı") })
        assertEquals(setOf(own.id), tv.shown.keys.toSet())
        watcher.pass(emptySet(), emptyList())
        assertTrue(tv.shown.toString(), tv.shown.isEmpty())
    }

    /** Emniyet: göndericide izleyicinin bilmediği kutu turun sonunda kalkar; bildiği kutu ve telefon kartı kalır. */
    @Test
    fun boxUnknownToTheWatcherIsRemovedAtTheEndOfThePass() {
        val server = SubtitleServer(0)
        val log = mutableListOf<String>()
        val watcher = RegionWatcher({ message }, { "Lamar sana bir mesaj gönderdi." }, server)
        watcher.onLog = { synchronized(log) { log.add(it) } }
        val box = TextBox(0.5, 0.5, 0.7, 0.6)
        server.sendRegion("game-phone", "Alo", box, 0.03)
        server.sendRegion("auto-9", "Eski çeviri", box, 0.03)
        repeat(2) { watcher.pass(setOf(auto.id), listOf(auto to RegionWatcher.Crop(Unit, signature(1), picture))) }
        assertEquals(setOf("auto-1", "game-phone"), server.liveRegionIds)
        assertEquals(1, log.count { it == "ek alan: sahipsiz kalan kutu kaldırıldı (auto-9)" })
        // Oturum biterken izleyicinin hiç kutusu yoksa da sahipsiz kutu kalmaz.
        val idle = RegionWatcher({ Reading.Empty }, { it }, server)
        idle.reset()
        assertEquals(setOf("game-phone"), server.liveRegionIds)
    }

    /** Çizim ayarı değişince kilit gösterdiklerini unutuyor; alan sonra kalkınca kutusu da kalkar. */
    @Test
    fun boxIsRemovedAfterTheDrawingSettingChanged() {
        val server = SubtitleServer(0)
        val watcher = RegionWatcher({ message }, { "Lamar sana bir mesaj gönderdi." }, server)
        repeat(2) { watcher.pass(setOf(auto.id), listOf(auto to RegionWatcher.Crop(Unit, signature(1), picture))) }
        assertEquals(setOf("auto-1"), server.liveRegionIds)
        watcher.writesBeside = true
        watcher.pass(emptySet(), emptyList())
        assertEquals(emptySet<String>(), server.liveRegionIds)
    }
}
