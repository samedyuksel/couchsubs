// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import com.couchsubs.mobile.settings.AppSettings
import com.couchsubs.mobile.settings.EngineChoice
import com.couchsubs.mobile.translation.AiProvider

/**
 * Okuma hattının ayarlardan okuduğu girdiler. Çeviri sürerken bunlar değişince okuyucular, çevirmenler ve paketler yeniden
 * kurulur; konsol ve TV bağlantısı sürer (Mac ve iPhone `PipelineChange`). Etkisi olmayan seçim (seçili olmayan motorun modeli,
 * İngilizce olmayan oyunda çevrimiçi motor) hattı yeniden kurdurmaz.
 */
class PipelineInputs private constructor(
    /** Oyunun dili (yazı tanıma, ücretsiz çeviri, paketler). */
    val language: String,
    /** Oyun paketleri kullanılıyor. */
    val packs: Boolean,
    /** Gerçekte çeviren motor, modeli ya da sunucusuyla. */
    val engine: String,
    private val key: String,
) {
    companion object {
        private const val FREE = "FREE"

        fun of(settings: AppSettings): PipelineInputs {
            val engine = settings.engine
            val provider = when (engine) {
                EngineChoice.GEMINI -> AiProvider.GEMINI
                EngineChoice.OPENAI -> AiProvider.OPENAI
                EngineChoice.CLAUDE -> AiProvider.CLAUDE
                EngineChoice.DEEPSEEK -> AiProvider.DEEPSEEK
                EngineChoice.FREE, EngineChoice.DEEPL, EngineChoice.LOCAL -> null
            }
            return of(settings.sourceLanguage, settings.packsEnabled, engine, provider?.let(settings::aiModel),
                if (engine == EngineChoice.FREE) null else settings.apiKey(engine), settings.localAiServer?.engineId, settings.geminiPaidTier)
        }

        fun of(language: String, packsEnabled: Boolean, engine: EngineChoice, model: String?, key: String?, localServer: String?,
               geminiPaidTier: Boolean): PipelineInputs {
            val english = language == "en"
            val secret = key.orEmpty()
            // Çevrimiçi motorlar yalnız İngilizce oyunları çevirir; anahtarı ya da sunucusu olmayan motor yerine ücretsiz çeviri.
            val used = when {
                !english || engine == EngineChoice.FREE -> FREE
                engine == EngineChoice.LOCAL -> localServer ?: FREE
                secret.isBlank() -> FREE
                engine == EngineChoice.GEMINI && geminiPaidTier -> "$engine ${model.orEmpty()} (ücretli)".trim()
                else -> "$engine ${model.orEmpty()}".trim()
            }
            return PipelineInputs(language, packsEnabled && english, used, if (used == FREE) "" else secret)
        }

        /**
         * Yeni paketler ([changed]) için hattın yeniden kurulması gerekiyor mu: paketler kullanılıyor ama hat onlarsız kurulmuş.
         * Paketli hat yerinde yenilenir, deneme modu paket kullanmaz.
         */
        fun reopensPacks(now: PipelineInputs, changed: Boolean, opened: Boolean, demo: Boolean): Boolean =
            changed && now.packs && !opened && !demo
    }

    override fun equals(other: Any?): Boolean = other is PipelineInputs && language == other.language && packs == other.packs &&
        engine == other.engine && key == other.key

    override fun hashCode(): Int = listOf(language, packs, engine, key).hashCode()

    /** Günlük satırı: neyin değiştiği. Anahtarın kendisi yazılmaz. */
    fun changeFrom(old: PipelineInputs): String = listOfNotNull(
        if (language != old.language) "oyun dili ${old.language} → $language" else null,
        if (engine != old.engine) "motor ${old.engine} → $engine" else null,
        if (engine == old.engine && key != old.key) "anahtar" else null,
        if (packs != old.packs) "paketler ${if (packs) "açık" else "kapalı"}" else null,
    ).joinToString(", ")
}
