// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.tv.InstalledTv
import com.couchsubs.mobile.tv.TvAppStatus
import com.couchsubs.mobile.tv.TvBrand
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/** Cihazlar › TV kartındaki "TV Uygulaması" satırı ile TV girişinin nedeni, çeviri ekranının yardımcı düğmelerinin sığması. */
class SettingRowsTest {
    private val tv = InstalledTv(TvBrand.LG, "192.168.1.20")

    @Test fun `TV yok kurulu degil Kur`() {
        val row = TvAppRowState.of(paired = false, saved = null, running = null, connected = false, status = TvAppStatus.Unknown)
        assertEquals(VersionStatus.NOT_INSTALLED, row.status)
        assertEquals(TvAppRowState.Action.INSTALL, row.action)
        assertNull(row.version)
    }

    @Test fun `guncel surum yesil Yeniden Kur`() {
        val row = TvAppRowState.of(true, "0.9.140", null, true, TvAppStatus.UpToDate("0.9.149"))
        assertEquals(TvAppRowState("0.9.149", VersionStatus.UP_TO_DATE, TvAppRowState.Action.REINSTALL), row)
    }

    @Test fun `eski surum Guncelle, Play kopyasinda Play metni`() {
        val old = TvAppRowState.of(true, "0.9.140", null, false, TvAppStatus.Outdated(tv, "0.9.140", "0.9.149"))
        assertEquals(TvAppRowState("0.9.140", VersionStatus.UPDATE, TvAppRowState.Action.UPDATE), old)
        val play = TvAppRowState.of(true, "0.9.140", null, true, TvAppStatus.Outdated(tv, "0.9.140", "0.9.149", fromPlay = true))
        assertEquals("0.9.140", play.playVersion)
    }

    @Test fun `durum bilinmiyorsa yalniz surum yazilir`() {
        val saved = TvAppRowState.of(true, "0.9.140", null, false, TvAppStatus.Unknown)
        assertEquals(TvAppRowState("0.9.140", null, TvAppRowState.Action.REINSTALL), saved)
        // Kayıtlı sürüm yok ama bağlı TV uygulaması sürümünü bildirdi.
        assertEquals("0.9.149", TvAppRowState.of(true, null, "0.9.149", true, TvAppStatus.Unknown).version)
        // Sürüm hiç bilinmiyor ve uygulama hiç bağlanmadı: "Güncel" ya da "Kurulu değil" denmez.
        val nothing = TvAppRowState.of(true, "", null, false, TvAppStatus.Unknown)
        assertEquals(TvAppRowState(null, null, TvAppRowState.Action.INSTALL), nothing)
        assertEquals(TvAppRowState.Action.REINSTALL, TvAppRowState.of(true, null, null, true, TvAppStatus.UpToDate("")).action)
    }

    @Test fun `eski surumu calistiran TVde calisan surum yazilir`() {
        val row = TvAppRowState.of(true, "0.9.149", null, true, TvAppStatus.RunningStale(tv, "0.9.140", "0.9.149"))
        assertEquals("0.9.140", row.version)
        assertNull(row.status)
    }

    @Test fun `TV girisi nedeni`() {
        assertEquals(TvInputUse.NEEDS_TV, TvInputUse.of(null, awaitsTv = false, showsOnTv = true))
        assertEquals(TvInputUse.ANDROID_TV, TvInputUse.of(null, awaitsTv = true, showsOnTv = true))
        assertEquals(TvInputUse.ANDROID_TV, TvInputUse.of(TvBrand.ANDROID_TV, awaitsTv = false, showsOnTv = false))
        assertEquals(TvInputUse.NOT_ON_TV, TvInputUse.of(TvBrand.SAMSUNG, awaitsTv = false, showsOnTv = false))
        assertEquals(TvInputUse.AVAILABLE, TvInputUse.of(TvBrand.LG, awaitsTv = false, showsOnTv = true))
        assertNull(TvInputUse.AVAILABLE.reason)
    }

    @Test fun `yardimci dugmeler once tam sonra kisa ad`() {
        // İki düğme: tam adlar 100 ve 60, kısa adlar 50 ve 30 genişlikte.
        val titles = listOf(100f, 60f)
        val short = { index: Int, scale: Float -> (if (index == 0) 50f else 30f) * scale }
        assertEquals(HelperFit(listOf(true, true), 1f), HelperFit.of(100f, titles, short))
        // Yalnız tam adı sığmayan düğme kısa adıyla yazılır.
        assertEquals(HelperFit(listOf(false, true), 1f), HelperFit.of(80f, titles, short))
        // Kısa ad da sığmıyor (büyük yazı): satırın yazıları birlikte, sığana dek küçülür.
        val small = HelperFit.of(40f, titles, short)
        assertEquals(listOf(false, false), small.full)
        assertEquals(0.8f, small.scale, 0.001f)
        // Çok dar: en çok yarıya iner.
        assertEquals(HelperFit.MIN_SCALE, HelperFit.of(5f, titles, short).scale, 0.001f)
        assertEquals(HelperFit.MIN_SCALE, HelperFit.of(-5f, titles, short).scale, 0.001f)
    }
}
