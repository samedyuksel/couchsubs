// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.tv.TvBrand
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** TV kurulumu ekrandan çıkılınca kesilmez, sonucu yazılır, geri dönülünce durumu görünür. */
class TvInstallFlowTest {
    private class Form : TvInstallForm<String>("boş", { it.startsWith("adım") })

    private val runner = TvInstallRunner(CoroutineScope(Dispatchers.Unconfined))

    @Test
    fun leavingTheScreenKeepsTheInstallAndItsResult() {
        val form = Form()
        val tv = CompletableDeferred<String>()
        var recorded: String? = null
        form.open("192.168.1.20", keep = false)
        assertTrue(runner.start(TvBrand.LG) {
            form.state = "adım: kuruluyor"
            recorded = tv.await()
            form.state = "bitti"
        })
        // Ekrandan çıkıldı.
        form.close()
        runner.seen()
        assertTrue(runner.running)
        assertEquals(TvBrand.LG, runner.brand)
        // Geri dönüldü: adım ve adres yerinde, ikinci kurulum başlamaz.
        form.open("", keep = runner.brand == TvBrand.LG)
        assertEquals("adım: kuruluyor", form.state)
        assertEquals("192.168.1.20", form.address)
        assertFalse(runner.start(TvBrand.SAMSUNG) { error("aynı anda ikinci kurulum") })
        form.close()
        // Ekran kapalıyken bitti: TV kaydı yazıldı, sonuç ilk açılışta görünür.
        tv.complete("0.9.149")
        assertEquals("0.9.149", recorded)
        assertFalse(runner.running)
        form.open("", keep = runner.brand == TvBrand.LG)
        assertEquals("bitti", form.state)
        // Sonuç görülüp çıkılınca form temizlenir.
        form.close()
        runner.seen()
        assertNull(runner.brand)
        form.open("192.168.1.30", keep = false)
        assertEquals("boş", form.state)
        assertEquals("192.168.1.30", form.address)
    }

    @Test
    fun aFailedInstallDoesNotBlockTheNextOne() {
        assertTrue(runner.start(TvBrand.SAMSUNG) { })
        assertFalse(runner.running)
        assertTrue(runner.start(TvBrand.ANDROID_TV) { })
        assertEquals(TvBrand.ANDROID_TV, runner.brand)
    }
}
