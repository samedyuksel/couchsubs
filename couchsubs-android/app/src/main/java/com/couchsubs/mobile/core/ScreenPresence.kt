// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.sqrt

/**
 * Ekran yazısı çevirisinin takibi (Mac/iPhone: ScreenPresence.swift, Windows: ScreenPresence.cs; aynı kural, aynı eşikler):
 * her karede, çevirisi gösterilen her öğenin kutusunun küçük gri izi ([COLS] x [ROWS]) ilk görüldüğü izle karşılaştırılır
 * (Pearson ilintisinin büyüklüğü; seçim gezince ters dönen renk aynı yazıdır). İz düzleşti ya da ilinti
 * [INSTANT_CORRELATION]'ın altında: çeviri aynı karede kalkar. [GONE_CORRELATION]'ın altında [SETTLE_FRAMES] kare kalırsa da
 * kalkar; [BACK_CORRELATION]'a [SETTLE_FRAMES] kare çıkarsa geri gelir. İlk izi düz öğe hemen yok sayılır. "Ekranı çevir"
 * (tek seferlik) öğeleri anında kalkmaz (CS-K8SY6V): başvuru izi yazılı görünür öğelerin çoğunluğu en az
 * [ONE_SHOT_SETTLE_FRAMES] kare (~1 sn) bozuk kaldıysa o karede izi bozuk olan bütün "Ekranı çevir" öğeleri birlikte kalkar;
 * çoğu yerindeyken tek öğe kalkmaz, ilk izi düz öğe yalnız bu çoğunlukla kalkar. Telefon kartı, balonlar, sohbet paneli ve
 * özgün stili olmayan öğe izlenmez. Ortak deneme dosyası fixtures/screen-presence.json.
 */
class ScreenPresence {
    companion object {
        const val COLS = 24
        const val ROWS = 6
        const val GONE_CORRELATION = 0.5
        const val INSTANT_CORRELATION = 0.3
        const val BACK_CORRELATION = 0.8
        const val SETTLE_FRAMES = 2
        /** "Ekranı çevir" öğelerinin çoğunluğu bu kadar kare (~1 sn) üst üste bozuk kalmadan hiçbiri kalkmaz. */
        const val ONE_SHOT_SETTLE_FRAMES = 5
        const val FLAT_DEVIATION = 6.0
        /** Bir hücreden en çok bu kadar x bu kadar piksel örneklenir (büyük kutuda maliyet sınırı). */
        private const val CELL_SAMPLES = 8

        fun tracks(item: ScreenTranslation.Item): Boolean = item.look != null && ScreenFit.takesPart(item) && item.panel == null

        private fun key(item: ScreenTranslation.Item): String {
            fun r(v: Double) = Math.round(v * 1000)
            return "${item.source}|${r(item.box.left)},${r(item.box.top)},${r(item.box.right)},${r(item.box.bottom)}"
        }

        /** İki izin ilintisinin büyüklüğü (0…1); biri düzse null. */
        internal fun correlation(a: List<Int>, b: List<Int>): Double? {
            if (a.size != b.size || a.isEmpty()) return null
            val n = a.size.toDouble()
            val ma = a.sum() / n
            val mb = b.sum() / n
            var sab = 0.0
            var saa = 0.0
            var sbb = 0.0
            for (i in a.indices) {
                val x = a[i] - ma
                val y = b[i] - mb
                sab += x * y
                saa += x * x
                sbb += y * y
            }
            if (sqrt(saa / n) < FLAT_DEVIATION || sqrt(sbb / n) < FLAT_DEVIATION) return null
            return abs(sab / sqrt(saa * sbb))
        }

        /** İzin parlaklık sapması (standart sapma). */
        internal fun deviation(a: List<Int>): Double {
            if (a.isEmpty()) return 0.0
            val n = a.size.toDouble()
            val m = a.sum() / n
            return sqrt(a.sumOf { (it - m) * (it - m) } / n)
        }

        private fun flat(a: List<Int>): Boolean = a.isEmpty() || deviation(a) < FLAT_DEVIATION

        /** Günlük notu: "çoğunluk 3/3, 5 kare; ilinti 0,12, iz sapması 3,4" (Mac/Windows aynı biçim). */
        fun note(kind: String?, score: Double?, deviation: Double): String {
            fun number(v: Double, format: String) = String.format(Locale.ROOT, format, v).replace('.', ',')
            val measured = "ilinti ${score?.let { number(it, "%.2f") } ?: "yok"}, iz sapması ${number(deviation, "%.1f")}"
            return if (kind == null) measured else "$kind; $measured"
        }

        /**
         * Kutunun izi: kutu [COLS] x [ROWS] ızgaraya bölünür, her hücrenin ortalama parlaklığı ([luma]: piksel, 0-255). Mac'teki
         * küçültmeyle aynı; hücrenin tek orta pikseli ince yazıyı ıskalayıp izi düz gösteriyordu (CS-K8SY6V, Windows aynı).
         */
        fun patch(box: TextBox, width: Int, height: Int, luma: (Int, Int) -> Int): List<Int>? {
            if (width <= 0 || height <= 0) return null
            val x0 = box.left * width
            val y0 = box.top * height
            val w = (box.right - box.left) * width
            val h = (box.bottom - box.top) * height
            if (w < 2 || h < 2) return null
            return (0 until COLS * ROWS).map { i ->
                val r = i / COLS
                val c = i % COLS
                cell(x0 + c * w / COLS, y0 + r * h / ROWS, w / COLS, h / ROWS, width, height, luma)
            }
        }

        /**
         * Hücrenin ([left], [top]; boyu [width] x [height] piksel) ortalama parlaklığı: en çok [CELL_SAMPLES] x [CELL_SAMPLES]
         * eşit aralıklı noktadan örneklenir (Windows ScreenPresence.Cell aynı).
         */
        internal fun cell(left: Double, top: Double, width: Double, height: Double, frameWidth: Int, frameHeight: Int,
                          luma: (Int, Int) -> Int): Int {
            val nx = ceil(width).toInt().coerceIn(1, CELL_SAMPLES)
            val ny = ceil(height).toInt().coerceIn(1, CELL_SAMPLES)
            var sum = 0L
            for (j in 0 until ny) {
                for (i in 0 until nx) {
                    val x = (left + (i + 0.5) * width / nx).toInt().coerceIn(0, frameWidth - 1)
                    val y = (top + (j + 0.5) * height / ny).toInt().coerceIn(0, frameHeight - 1)
                    sum += luma(x, y)
                }
            }
            return (sum / (nx * ny)).toInt()
        }
    }

    private class Entry(val reference: List<Int>, var visible: Boolean, val flatReference: Boolean = false) {
        var streak = 0
    }

    private class Look(val entry: Entry, val score: Double?, val deviation: Double, val bad: Boolean)

    private var entries = mutableMapOf<String, Entry>()

    /**
     * Son [visible] çağrısında görünürlüğü değişen öğelerin (sırasıyla) nedeni: kaldırma türü (anlık, yerleşik, çoğunluk),
     * ilinti ve iz sapması (günlük için; [note]).
     */
    var reasons: Map<Int, String> = emptyMap()
        private set

    /**
     * Bu karede görünür olan öğeler. [patch]: öğenin kutusunun bu karedeki izi (null: kutu karenin dışında, öğe görünür kalır).
     * Listede olmayan öğeler unutulur. [oneShot]: listenin başındaki bu kadar öğe "Ekranı çevir" sonucudur (anında kalkmaz,
     * çoğunlukla kalkar).
     */
    fun visible(items: List<ScreenTranslation.Item>, oneShot: Int = 0, patch: (TextBox) -> List<Int>?): List<Boolean> {
        val kept = mutableMapOf<String, Entry>()
        val looks = ArrayList<Look?>(items.size)
        val result = ArrayList<Boolean>(items.size)
        val notes = mutableMapOf<Int, String>()
        // 1. Her öğenin izi ölçülür, bozuk (ya da geri gelen) kare sayısı güncellenir.
        for ((index, item) in items.withIndex()) {
            if (!tracks(item)) {
                looks.add(null)
                result.add(true)
                continue
            }
            val key = key(item)
            val now = patch(item.box)
            if (now == null) {
                entries[key]?.let { kept[key] = it }
                looks.add(null)
                result.add(entries[key]?.visible ?: true)
                continue
            }
            val entry = kept[key] ?: entries[key]
            if (entry == null) {
                val flat = flat(now)
                val fresh = Entry(now, index < oneShot || !flat, index < oneShot && flat)
                kept[key] = fresh
                looks.add(null)
                result.add(fresh.visible)
                continue
            }
            val measured = correlation(entry.reference, now)
            val score = measured ?: 0.0
            val flips = if (entry.visible) score < GONE_CORRELATION else score >= BACK_CORRELATION
            entry.streak = if (flips) entry.streak + 1 else 0
            kept[key] = entry
            looks.add(Look(entry, measured, deviation(now), entry.visible && score < GONE_CORRELATION))
            result.add(entry.visible)
        }
        // 2. "Ekranı çevir": başvuru izi yazılı görünür öğelerin çoğunluğu ~1 sn bozuk kaldıysa sayfa değişti.
        var voters = 0
        var settled = 0
        for (index in 0 until minOf(oneShot, looks.size)) {
            val look = looks[index] ?: continue
            if (!look.entry.visible || look.entry.flatReference) continue
            voters++
            if (look.bad && look.entry.streak >= ONE_SHOT_SETTLE_FRAMES) settled++
        }
        val pageGone = voters > 0 && settled * 2 > voters
        // 3. Kararlar.
        for (index in looks.indices) {
            val look = looks[index] ?: continue
            val entry = look.entry
            val kind: String?
            if (entry.visible) {
                kind = when {
                    index < oneShot -> if (pageGone && look.bad) "çoğunluk $settled/$voters, ${entry.streak} kare" else continue
                    // Yazı silindi (iz düz) ya da yerinde bambaşka yazı var: beklemeden, bu karede kalkar.
                    (look.score ?: 0.0) < INSTANT_CORRELATION -> "anlık"
                    entry.streak >= SETTLE_FRAMES -> "yerleşik, ${entry.streak} kare"
                    else -> continue
                }
            } else {
                if (entry.streak < SETTLE_FRAMES) continue
                kind = null
            }
            entry.visible = !entry.visible
            entry.streak = 0
            result[index] = entry.visible
            notes[index] = note(kind, look.score, look.deviation)
        }
        entries = kept
        reasons = notes
        return result
    }

    /** Öğenin özgün yazısı kalktı mı (son karede yok sayıldı). */
    fun hidden(item: ScreenTranslation.Item): Boolean = tracks(item) && entries[key(item)]?.visible == false

    fun reset() {
        entries = mutableMapOf()
        reasons = emptyMap()
    }
}
