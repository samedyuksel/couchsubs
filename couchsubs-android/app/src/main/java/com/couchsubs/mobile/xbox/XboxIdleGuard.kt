// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.xbox

/**
 * Xbox'ın boşta atmasına karşı kumandadan küçük dokunuşların zamanı (#1599, #1826; Mac/iPhone `XboxIdleGuard` ile aynı).
 * Oyuncu Xbox'a bağlı kendi kumandasıyla oynar, yayına girdi gitmez; Xbox `WarningForBeingIdle` gönderip `secondsUntilKick`
 * sn sonra `KickForBeingIdle` ile kapatır.
 *
 * #1599 uyarıda tek dokunuş gönderiyordu. Günlüklerde (#1826, #1717, CS-T5EBG4, CS-MHR3KN, CS-6KD36K) bu tek dokunuş yalnız
 * uyarının ardından oyun odağını kaybetmediğinde işe yaradı; uyarıdan 0,1-0,3 sn sonra titleinfo `focused:false` geldiğinde
 * her seferinde 120 sn sonra atıldı. Şimdi: yayın sürerken 4 dk'da bir önleyici dokunuş, uyarıda hemen, oyun odağı gidince
 * yine ve geri sayım boyunca 5/15/30/60/90. sn'de. Ortak deneme dosyası fixtures/xbox-idle-guard.json.
 */
class XboxIdleGuard {
    private var lastPulseMs: Double? = null
    private var warningAtMs: Double? = null
    private var warningWindowMs = 0.0
    private var retries = 0

    /** El sıkışma tamam: önleyici dokunuşun sayacı başlar. */
    fun start(atMs: Double) {
        lastPulseMs = atMs
        warningAtMs = null
        retries = 0
    }

    /** Boşta uyarısı geldi: dokunuş hemen gider (true). */
    fun warning(atMs: Double, secondsUntilKick: Int?): Boolean {
        warningAtMs = atMs
        warningWindowMs = (secondsUntilKick ?: DEFAULT_KICK_SECONDS) * 1000.0
        retries = 0
        lastPulseMs = atMs
        return true
    }

    /** Xbox'ın titleinfo bildirimi: geri sayım sürerken oyun odağı gittiyse dokunuş yinelenir (true). */
    fun focus(focused: Boolean, atMs: Double): Boolean {
        val warningAt = warningAtMs
        if (focused || warningAt == null || atMs - warningAt >= warningWindowMs) return false
        lastPulseMs = atMs
        return true
    }

    /** Döngü turu: dokunuş zamanı geldiyse true. */
    fun tick(atMs: Double): Boolean {
        val last = lastPulseMs ?: return false
        val warningAt = warningAtMs
        if (warningAt != null) {
            val since = atMs - warningAt
            if (since >= warningWindowMs) {
                warningAtMs = null
            } else if (retries < RETRY_MS.size && since >= RETRY_MS[retries]) {
                while (retries < RETRY_MS.size && since >= RETRY_MS[retries]) retries++
                lastPulseMs = atMs
                return true
            }
        }
        if (atMs - last < KEEP_ALIVE_MS) return false
        lastPulseMs = atMs
        return true
    }

    companion object {
        /** Önleyici dokunuş aralığı: Xbox'ın uyarısı son girdiden ~10 dk sonra geliyor (günlüklerde 10 dk 10 sn arayla). */
        const val KEEP_ALIVE_MS = 240_000.0
        /** Uyarıdan sonra yinelenen dokunuşlar (uyarı anından ms). */
        val RETRY_MS = doubleArrayOf(5_000.0, 15_000.0, 30_000.0, 60_000.0, 90_000.0)
        const val DEFAULT_KICK_SECONDS = 120
    }
}
