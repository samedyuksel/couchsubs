// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809, CS-XDRMVH). TV'nin Play Store'undan kurulan kopyanın
 * güncellemesi yalnız mağazadan gelir, mağazadaki sürüm bu cihazdaki paketten haftalarca geride kalabilir: "güncelleyin" denince
 * TV'de yalnız "Aç" ve "Kaldır" çıkıyordu. Bu yüzden mağaza kopyası için öneri, kopya ancak [MIN_PLAY_VERSION]'dan eskiyse çıkar.
 *
 * TV 0.9.149'dan beri Play kopyası akışta `store=play` bildirir. Mağazaya ondan önce yalnız [UNMARKED_PLAY_VERSIONS] çıktı;
 * bu iki sürümde kaynak, bu cihazın kaydından ya da TV'deki kopyanın imzasından anlaşılır, yoksa bilinmiyordur ve öneri çıkmaz.
 * Kaynağını bildirmeyen başka her sürüm telefondan ya da bilgisayardan hata ayıklamayla (ADB) kurulmuştur.
 *
 * Mac/iPhone `TVAppSource`, Windows `TvAppSource` ile aynı; ortak deneme dosyası tv-app-source.json.
 */
object TvAppSource {
    enum class Source(val label: String) {
        PLAY("Google Play"),
        ADB("hata ayıklama/ADB"),
        UNKNOWN("bilinmiyor, Google Play kopyası olabilir"),
    }

    /** Bu cihazın TV kaydında kopya için bilinenler: Play kopyası mı (null: bilinmiyor) ve son bilinen sürümü. */
    data class Known(val fromPlay: Boolean?, val version: String?)

    /**
     * Desteklenen en eski mağaza sürümü: bu sürümün kullandığı sunucu yolları ve olayları bugün de aynı (sonraki sürümler yalnız
     * alan ekledi). TV ile bu cihaz arasındaki bir değişiklik eski TV uygulamasını bozarsa artırılır.
     */
    const val MIN_PLAY_VERSION = "0.9.140"

    /** Mağazaya gönderilmiş, kaynağını bildirmeyen sürümler. */
    val UNMARKED_PLAY_VERSIONS = setOf("0.9.140", "0.9.148")

    /** [evidence]: TV'nin bildirdiği `store=play` ya da kopyanın okunan imzası (true: Play, false: bizim anahtarımız, null: yok). */
    fun of(version: String, evidence: Boolean?, known: Known? = null): Source = when {
        evidence != null -> if (evidence) Source.PLAY else Source.ADB
        version !in UNMARKED_PLAY_VERSIONS -> Source.ADB
        known?.fromPlay == true -> Source.PLAY
        // Bu cihaz daha yeni bir sürüm kurmuştu; TV eskisini bildiriyorsa kopya kaldırılıp mağazadan kurulmuştur.
        known?.fromPlay == false -> if (isNewer(known.version.orEmpty(), version)) Source.PLAY else Source.ADB
        else -> Source.UNKNOWN
    }

    /** Mağaza kopyası bu cihazla çalışmayacak kadar eski mi. */
    fun isPlayCopyTooOld(version: String): Boolean = version.isEmpty() || isNewer(MIN_PLAY_VERSION, version)

    /** TV'deki [version] için güncelleme önerilsin mi ([bundled]: bu cihazdaki paketin sürümü). */
    fun suggestsUpdate(version: String, bundled: String, source: Source): Boolean =
        SubtitleServer.isTvAppOutdated(version, bundled) && (source == Source.ADB || isPlayCopyTooOld(version))

    /**
     * TV'ye `link` olayıyla bildirilecek paket sürümü (boş: bildirilmez). TV uygulaması kendisinden yenisini görünce panelinde
     * "TV uygulaması eski" yazıyor; öneri çıkmayacak Android TV kopyasına bildirilmez.
     */
    fun latestFor(platform: TvAppPlatform?, version: String, reportsPlay: Boolean, bundled: String, known: Known?): String {
        if (platform != TvAppPlatform.ANDROID || !SubtitleServer.isTvAppOutdated(version, bundled)) return bundled
        return if (suggestsUpdate(version, bundled, of(version, if (reportsPlay) true else null, known))) bundled else ""
    }

    /** Günlük satırı: TV'de çalışan sürüm, kaynağı, bu cihazdaki paket ve önerinin neden çıktığı ya da çıkmadığı. */
    fun logLine(version: String, bundled: String, source: Source): String {
        val suggests = suggestsUpdate(version, bundled, source)
        val reason = when {
            bundled.isEmpty() -> "paket sürümü bilinmiyor"
            !SubtitleServer.isTvAppOutdated(version, bundled) -> "güncel"
            source == Source.ADB -> "paket daha yeni"
            suggests -> "mağaza kopyası desteklenen en eski sürümden, $MIN_PLAY_VERSION, eski"
            else -> "mağaza kopyası desteklenen en eski sürümden, $MIN_PLAY_VERSION, eski değil; güncellemesi mağazadan kendiliğinden gelir"
        }
        return "TV uygulaması ${version.ifEmpty { "< 0.9.69" }} (kaynak: ${source.label}), paket ${bundled.ifEmpty { "?" }}: " +
            "güncelleme ${if (suggests) "önerildi" else "önerilmedi"} ($reason)"
    }

    private fun isNewer(version: String, than: String) = version.isNotEmpty() && SubtitleServer.isTvAppOutdated(than, version)
}
