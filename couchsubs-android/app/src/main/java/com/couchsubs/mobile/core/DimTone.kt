// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import kotlin.math.max
import kotlin.math.min

/**
 * Soluk görüntü (#1385, CS-XV9U5D): bazı Xbox yayınlarında (Android, OPPO Reno4, 2560x1440, GTA 6) görüntünün bütün
 * parlaklığı dar bir aralığa sıkışık geliyor: üç ayrı oturumda (beta.110, .111, .119) karelerin en koyu %2'si 37–48, en
 * açık %98'i 89–134 (sınırlı aralıkta beyaz 235 olmalı). Oyunun beyaz yazısı ekran yazısı bulucunun açık nokta eşiğine
 * (160) hiç ulaşmıyor, hiçbir karo aday olmuyordu: otomatik ekran yazısı duraklatma menüsünde ve haritada bile "0 alan"
 * buluyor, harita düzeni hiç tanınmıyordu; yalnız GTA 6'nın hazır alanları (Help, Messages) çiziliyordu. Konsolun HDR
 * görüntüsünün yayın için SDR'ye çevrilmesi buna yol açabiliyor (TV'de HDMI'dan gelen görüntü normal).
 *
 * Kural: ardışık [RUN] örnekte karenin en açık binde beşi [high]'ın altında ve en koyu yüzde biri [low]'un üstündeyse
 * (siyah da beyaz da yok) görüntü soluk sayılır ve bulucunun gördüğü parlaklık o örneklerde görülen en koyu → [black],
 * en açık → [white] olacak şekilde açılır. Bir örnekte gerçek siyah ya da beyaz görülünce hemen bırakılır. Normal (SDR)
 * yayında siyah gölgeler ve beyaz arayüz yazısı birkaç saniye içinde mutlaka görüldüğü için kural devreye girmez.
 * Mac/iPhone (DimTone.swift) ve Windows (DimTone.cs) aynı kural; eşikler her platformun parlaklık ölçeğinde (Android
 * sınırlı aralık 16–235, Mac/iPhone ve Windows tam aralık 0–255).
 */
class DimTone(
    private val black: Int = 16,
    private val white: Int = 235,
    private val high: Int = 180,
    private val low: Int = 28,
    private val minWhite: Int = 120,
) {
    companion object {
        /** Soluk sayılmak için art arda bu kadar örnek (bulucu en çok 10 Hz örnekler: en az 3 sn). */
        const val RUN = 30
        /** Açılan aralığın en dar hâli (gürültünün aşırı büyütülmemesi için). */
        const val MIN_SPAN = 40

        /** Sınırlı aralıklı parlaklık (Android: Y düzlemi). */
        fun limited() = DimTone()

        /** Tam aralıklı parlaklık (RGB'den; Mac/iPhone ve Windows'un ölçeği, testler için). */
        fun full() = DimTone(black = 0, white = 255, high = 191, low = 14, minWhite = 121)
    }

    private var run = 0
    private var lo = 255
    private var hi = 0

    /** Açılan parlaklık tablosu (0–255 → 0–255); görüntü soluk değilse null. */
    var table: IntArray? = null
        private set

    /** Son değerlendirmenin en koyu ve en açık değeri (tanı). */
    val range: Pair<Int, Int> get() = lo to hi

    /**
     * Bir örneğin parlaklık histogramı ([histogram]: 256 kutu, [total] nokta). Görüntü soluk olmaya başladıysa ya da
     * olmaktan çıktıysa günlük satırı döner.
     */
    fun observe(histogram: IntArray, total: Int): String? {
        if (total <= 0) return null
        val darkest = percentile(histogram, total, 0.01)
        val brightest = percentile(histogram, total, 0.995)
        val was = table != null
        if (brightest < high && darkest >= low) {
            run++
            lo = min(lo, darkest)
            hi = max(hi, brightest)
        } else {
            run = 0
            lo = 255
            hi = 0
            table = null
            return if (was) "ekran yazısı: görüntü artık soluk değil (en koyu %1 $darkest, en açık binde 5 $brightest), " +
                "parlaklık açılmıyor" else null
        }
        if (run < RUN) return null
        val top = max(hi, minWhite)
        val bottom = min(lo, top - MIN_SPAN)
        table = IntArray(256) { v -> (black + (v - bottom) * (white - black) / (top - bottom)).coerceIn(0, 255) }
        return if (was) null else "ekran yazısı: görüntü soluk (en koyu %1 $lo, en açık binde 5 $hi; Xbox'ta konsolun HDR " +
            "görüntüsü olabilir), ekran yazısı aranırken parlaklık açılıyor"
    }

    fun reset() {
        run = 0
        lo = 255
        hi = 0
        table = null
    }

    private fun percentile(histogram: IntArray, total: Int, share: Double): Int {
        val target = share * total
        var sum = 0L
        for (v in 0 until 256) {
            sum += histogram[v]
            if (sum >= target) return v
        }
        return 255
    }
}
