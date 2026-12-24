// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import com.couchsubs.mobile.settings.EngineChoice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Çeviri sürerken hangi ayar değişince okuma hattı yeniden kurulur (Mac/iPhone PipelineChangeTests ile aynı kural). */
class PipelineInputsTest {
    private fun inputs(language: String = "en", packs: Boolean = true, engine: EngineChoice = EngineChoice.FREE, model: String? = null,
                       key: String? = null, local: String? = null, paid: Boolean = false) =
        PipelineInputs.of(language, packs, engine, model, key, local, paid)

    @Test
    fun engineModelKeyLanguageAndPacksRebuild() {
        val gemini = inputs(engine = EngineChoice.GEMINI, model = "a", key = "k1")
        assertNotEquals(inputs(), gemini)
        assertNotEquals(gemini, inputs(engine = EngineChoice.GEMINI, model = "b", key = "k1"))
        assertNotEquals(gemini, inputs(engine = EngineChoice.GEMINI, model = "a", key = "k2"))
        assertNotEquals(gemini, inputs(engine = EngineChoice.GEMINI, model = "a", key = "k1", paid = true))
        assertNotEquals(inputs(), inputs(language = "ja"))
        assertNotEquals(inputs(), inputs(packs = false))
        assertNotEquals(inputs(engine = EngineChoice.LOCAL, local = "local:http://192.168.1.20:11434:a"),
            inputs(engine = EngineChoice.LOCAL, local = "local:http://192.168.1.20:11434:b"))
    }

    /** Sonucu değiştirmeyen seçim hattı yeniden kurdurmaz. */
    @Test
    fun choicesWithoutEffectDoNotRebuild() {
        assertEquals(inputs(), inputs())
        // Anahtarı girilmemiş motor ücretsiz çeviriyle sürer.
        assertEquals(inputs(), inputs(engine = EngineChoice.DEEPL))
        assertEquals(inputs(), inputs(engine = EngineChoice.LOCAL))
        // İngilizce olmayan oyunda çevrimiçi motor ve paketler kullanılmaz.
        assertEquals(inputs(language = "ja"), inputs(language = "ja", packs = false, engine = EngineChoice.GEMINI, model = "a", key = "k"))
        // Ücretli Gemini seçimi öbür motorları etkilemez.
        assertEquals(inputs(engine = EngineChoice.CLAUDE, model = "a", key = "k"),
            inputs(engine = EngineChoice.CLAUDE, model = "a", key = "k", paid = true))
    }

    @Test
    fun logLineNamesTheChangeWithoutTheKey() {
        val before = inputs(engine = EngineChoice.GEMINI, model = "a", key = "secret-one")
        val after = inputs(engine = EngineChoice.GEMINI, model = "a", key = "secret-two")
        assertEquals("anahtar", after.changeFrom(before))
        assertFalse(after.toString().contains("secret"))
        assertEquals("oyun dili en → ja, motor GEMINI a → FREE, paketler kapalı", inputs(language = "ja").changeFrom(before))
        assertEquals("motor FREE → GEMINI a", before.changeFrom(inputs()))
    }

    /** Açılıştaki indirme oturum başladıktan sonra bitti: paketsiz kurulmuş hat yeniden kurulur, ötekiler yerinde yenilenir. */
    @Test
    fun packsArrivingAfterTheStartReopenAnUnpackedReading() {
        assertTrue(PipelineInputs.reopensPacks(inputs(), changed = true, opened = false, demo = false))
        assertFalse(PipelineInputs.reopensPacks(inputs(), changed = true, opened = true, demo = false))
        assertFalse(PipelineInputs.reopensPacks(inputs(), changed = false, opened = false, demo = false))
        assertFalse(PipelineInputs.reopensPacks(inputs(), changed = true, opened = false, demo = true))
        assertFalse(PipelineInputs.reopensPacks(inputs(packs = false), changed = true, opened = false, demo = false))
        assertFalse(PipelineInputs.reopensPacks(inputs(language = "ja"), changed = true, opened = false, demo = false))
    }
}
