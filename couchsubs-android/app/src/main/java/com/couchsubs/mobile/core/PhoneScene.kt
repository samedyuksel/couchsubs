// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Açık telefonun yerindeki sahnenin kaba görünüşü: telefonun gövdesini kaplayan 8×3 bloğun ortalama tonları. El titreyen
 * telefonda (#1385 CS-3XU7G3, CS-J2BUG2; Android beta.126) sıkı arama 30 sn'de 88 aramanın yalnız 13–37'sinde buluyor
 * ("kasa kenarı düz değil", "hoparlör yarığı yok"), iz benzerliği %0–55, telefon 1,0–1,1 sn'de kapanıp 0,7–8 sn'de yeniden
 * açılıyordu; her kapanışta TV'deki telefon kutusu siliniyordu. Kaba bloklar birkaç piksellik kaymadan etkilenmez: sahne
 * aynı kaldıkça telefon [GamePhoneTracker.STEADY_GRACE_MS]'e dek tutulur. Telefon indirilince yerinde oyunun sahnesi kalır,
 * blokların parlaklığı ya da deseni değişir ([same] tutmaz), telefon her zamanki sürede kapanır ve TV kutusu beklemeden
 * kalkar. Mac/iPhone (PhoneScene.swift) ve Windows (PhoneScene.cs) aynı örnekler ve eşikler.
 */
object PhoneScene {
    /** Blokların telefonun ekseni boyunca (0: hoparlör yarığı, 1: alt çentik) sınırları. */
    val ALONG = doubleArrayOf(0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1.0)
    /** Blokların eksene dik (boyun oranı) sınırları: telefonun gövdesi. */
    val ACROSS = doubleArrayOf(-0.24, -0.08, 0.08, 0.24)
    /** Her bloğun içinde bir yönde örnek sayısı (3×3). */
    const val STEPS = 3
    /** Ortalama ton (0–255) en çok bu kadar değişebilir. */
    const val MAX_TONE_SHIFT = 28.0
    /** Blok desenlerinin ilintisi (-1…1) en az bu olmalı (iki desenin de sapması [FLAT_SPREAD]'den büyükse). */
    const val MIN_CORRELATION = 0.45
    /** Blokların sapması (ton) bundan azsa desen düz sayılır: yalnız ortalamaya bakılır. */
    const val FLAT_SPREAD = 6.0
    /** İki desenin sapması en çok bu oranda farklı olabilir (düz telefon ekranının yerinde kalabalık sahne). */
    const val MAX_SPREAD_RATIO = 2.0

    /** [pose]'taki (görüntüye göre 0..1) telefonun blok ortalamaları (0–255); [raw] 400×225 ızgaranın ham tonu (dört noktanın tonu × 256). */
    fun measure(pose: GamePhoneGeometry.Pose, raw: (Int, Int) -> Int): DoubleArray? {
        val topX = pose.topX * 400
        val topY = pose.topY * 225
        val axisX = (pose.bottomX - pose.topX) * 400
        val h = (pose.bottomY - pose.topY) * 225
        if (!topX.isFinite() || !topY.isFinite() || !axisX.isFinite() || !h.isFinite() || h <= 20) return null
        val out = DoubleArray((ALONG.size - 1) * (ACROSS.size - 1))
        var k = 0
        for (i in 0 until ALONG.size - 1) {
            for (j in 0 until ACROSS.size - 1) {
                var sum = 0L
                for (a in 0 until STEPS) {
                    val t = ALONG[i] + (a + 0.5) / STEPS * (ALONG[i + 1] - ALONG[i])
                    for (b in 0 until STEPS) {
                        val r = ACROSS[j] + (b + 0.5) / STEPS * (ACROSS[j + 1] - ACROSS[j])
                        val x = Math.rint(topX + t * axisX + r * h).toInt()
                        val y = Math.rint(topY + t * h - r * axisX).toInt()
                        sum += raw(x.coerceIn(0, 399), y.coerceIn(0, 224))
                    }
                }
                out[k++] = sum.toDouble() / (STEPS * STEPS) / 1024
            }
        }
        return out
    }

    /**
     * Son gerçek gözlemdeki sahne ([recorded]) son yerde hâlâ aynı mı: ortalama ton [MAX_TONE_SHIFT]'ten az değişmiş ve desen
     * (iki taraf da düz değilse) en az [MIN_CORRELATION] ilintili.
     */
    fun same(recorded: DoubleArray, current: DoubleArray): Boolean {
        if (recorded.size != current.size || recorded.isEmpty()) return false
        val n = recorded.size.toDouble()
        val ma = recorded.sum() / n
        val mb = current.sum() / n
        if (abs(ma - mb) > MAX_TONE_SHIFT) return false
        var sab = 0.0
        var saa = 0.0
        var sbb = 0.0
        for (i in recorded.indices) {
            val a = recorded[i] - ma
            val b = current[i] - mb
            sab += a * b
            saa += a * a
            sbb += b * b
        }
        val sa = sqrt(saa / n)
        val sb = sqrt(sbb / n)
        if (sa < FLAT_SPREAD && sb < FLAT_SPREAD) return true
        if (sa < FLAT_SPREAD || sb < FLAT_SPREAD || maxOf(sa, sb) > MAX_SPREAD_RATIO * minOf(sa, sb)) return false
        return sab / sqrt(saa * sbb) >= MIN_CORRELATION
    }
}
