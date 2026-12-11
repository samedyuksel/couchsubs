// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Otomatik ekran yazısı alanında okunan satırların hangi süzgeçte atıldığı (#1774 tanısı, davranışı değiştirmez). Okuma
 * boş olmadığı hâlde bütün satırlar süzgeçlerde elenince alan "yazı okunmadı" diye reddediliyordu; hangi süzgecin attığı
 * günlükte görünmüyordu. Ret satırına [summary] eklenir: "okunan 7: sözcük değil 3, düşük güven 2; atılan: «…», «…»".
 * Süzgeç adları sabit sırada ([ORDER]), sıfır olanlar yazılmaz; ilk iki atılan satırın ilk 30 karakteri (sondaki boşluk
 * kırpılır). Mac/iPhone ReadTally.swift ve Windows ReadTally.cs aynı; ortak deneme dosyası fixtures/read-tally.json.
 */
class ReadTally(var read: Int = 0) {
    private val counts = HashMap<String, Int>()
    private val extra = ArrayList<String>()
    private val samples = ArrayList<String>()

    /** [text] satırı [filter] süzgecinde atıldı. */
    fun drop(filter: String, text: String) {
        if (filter !in counts && filter !in ORDER) extra.add(filter)
        counts[filter] = (counts[filter] ?: 0) + 1
        if (samples.size >= 2) return
        val plain = IconText.plain(text)
        if (plain.isEmpty()) return
        samples.add(if (plain.length > EXCERPT_LENGTH) plain.take(EXCERPT_LENGTH).trimEnd() + "…" else plain)
    }

    /** Süzgeçten geçerse true; geçmezse atılan satırı sayar. */
    fun keep(filter: String, text: String, kept: Boolean): Boolean {
        if (!kept) drop(filter, text)
        return kept
    }

    /** [before]'da olup [after]'da kalmayan satırlar (metne göre) [filter]'da atıldı. */
    fun dropped(filter: String, before: List<TextLine>, after: List<TextLine>) {
        if (before.size <= after.size) return
        val left = after.mapTo(ArrayList()) { it.text }
        val gone = ArrayList<String>()
        for (line in before) {
            val at = left.indexOf(line.text)
            if (at >= 0) left.removeAt(at) else gone.add(line.text)
        }
        for (i in 0 until before.size - after.size) drop(filter, gone.getOrElse(i) { "" })
    }

    /** Okunan satır ve süzgeç sayıları: "okunan 7: sözcük değil 3, düşük güven 2" (seyreltme anahtarı). */
    val countsText: String
        get() {
            val parts = (ORDER + extra).mapNotNull { name -> counts[name]?.let { "$name $it" } }
            return "okunan $read" + if (parts.isEmpty()) "" else ": " + parts.joinToString(", ")
        }

    /** Günlük satırı: sayılar ve ilk iki atılan satır. */
    val summary: String
        get() = countsText + if (samples.isEmpty()) "" else "; atılan: " + samples.joinToString(", ") { "«$it»" }

    /**
     * Ret satırının kendi seyreltmesi: aynı alan + aynı sayılar [REPEAT_MS]'de bir (DropLog'un dakika ve tekrar sınırına
     * takılmaz).
     */
    class Log {
        private val seen = HashMap<String, Long>()

        @Synchronized
        fun due(area: String, counts: String, now: Long): Boolean {
            val key = "$area|$counts"
            seen[key]?.let { if (now >= it && now - it < REPEAT_MS) return false }
            if (seen.size > 128) seen.clear()
            seen[key] = now
            return true
        }
    }

    companion object {
        /** Süzgeçlerin günlükteki sırası (okuma hattındaki sırayla); bilinmeyen ad sona, eklendiği sırayla. */
        val ORDER = listOf("telefon", "altyazı", "harita tuş çubuğu", "tuş çubuğu", "çöp", "paket etiketi", "eğik",
            "tuhaf harf", "logo", "sözcük değil", "saat", "kenar", "düşük güven", "emin değil")
        const val EXCERPT_LENGTH = 30
        const val REPEAT_MS = 15_000L
        /** Ret satırını tanıyan parça: kalıcı günlüğün seyreltmesi ([com.couchsubs.mobile.translation.DiagnosticThrottle]) bu satırı yeniden seyreltmez. */
        const val LOG_MARK = "otomatik alan çevrilmedi, yazı okunmadı"
    }
}
