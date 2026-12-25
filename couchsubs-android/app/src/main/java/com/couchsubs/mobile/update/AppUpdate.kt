// SPDX-License-Identifier: AGPL-3.0-only
// Ayarlar kökündeki "Uygulama Sürümü" satırının durumu: Google Play'e yalnız "yeni sürüm var mı" diye sorulur (Play In-App
// Updates); indirme ve kurma Play sayfasında yapılır. Play'den kurulmamış ya da deneme derlemesinde hiç sorulmaz ve durum
// yazılmaz; Play'e ulaşılamazsa da yazılmaz. iPhone'da aynı satır App Store'a sorar.
package com.couchsubs.mobile.update

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import com.couchsubs.mobile.BuildConfig
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Kurulu sürümün mağazaya göre durumu; [UNKNOWN]: sorulmadı ya da yanıt yok (ekranda hiçbir şey yazmaz). */
enum class AppUpdateState { UNKNOWN, UP_TO_DATE, AVAILABLE }

/** Sorma ve karar kuralları (ağ ve Play kitaplığı yok; testli). */
object AppUpdateRule {
    const val PLAY_STORE = "com.android.vending"
    /** Aynı açılışta sayfaya her dönüşte Play'e yeniden sorulmasın. */
    const val ASK_AGAIN_MS = 6 * 60 * 60 * 1000L

    /** Yalnız Google Play'den kurulmuş yayın derlemesinde sorulur (elle kurulan APK, F-Droid benzeri kaynak, deneme derlemesi değil). */
    fun asks(installer: String?, debug: Boolean): Boolean = !debug && installer == PLAY_STORE

    /** Son yanıttan ([answeredAt], yoksa null) bu yana yeniden sorma zamanı geldi mi; saat geri alınmışsa da sorulur. */
    fun due(answeredAt: Long?, now: Long): Boolean = answeredAt == null || now - answeredAt !in 0 until ASK_AGAIN_MS

    /** Play'in yanıtı ([UpdateAvailability]) ekrandaki duruma; tanınmayan yanıt durum sayılmaz. */
    fun state(availability: Int): AppUpdateState = when (availability) {
        UpdateAvailability.UPDATE_AVAILABLE, UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS -> AppUpdateState.AVAILABLE
        UpdateAvailability.UPDATE_NOT_AVAILABLE -> AppUpdateState.UP_TO_DATE
        else -> AppUpdateState.UNKNOWN
    }

    /** Ekrandaki sürüm: "0.1.0-beta.135" → "beta.135"; ön eki olmayan sürüm olduğu gibi. */
    fun shownVersion(name: String): String = name.substringAfter('-', name).ifEmpty { name }
}

object AppUpdate {
    private const val TAG = "CouchSubsUpdate"
    private val flow = MutableStateFlow(AppUpdateState.UNKNOWN)
    val state: StateFlow<AppUpdateState> = flow
    @Volatile private var answeredAt: Long? = null

    /** Ayarlar açılınca: Play'e yeni sürüm olup olmadığı sorulur. Her hata sessizdir; son bilinen durum korunur. */
    fun refresh(context: Context) {
        val app = context.applicationContext
        if (!AppUpdateRule.asks(installer(app), BuildConfig.DEBUG)) return
        if (!AppUpdateRule.due(answeredAt, System.currentTimeMillis())) return
        runCatching {
            AppUpdateManagerFactory.create(app).appUpdateInfo
                .addOnSuccessListener { info ->
                    answeredAt = System.currentTimeMillis()
                    flow.value = AppUpdateRule.state(info.updateAvailability())
                }
                .addOnFailureListener { error -> Log.i(TAG, "Play'e sürüm sorulamadı: ${error.message}") }
        }.onFailure { Log.i(TAG, "Play'e sürüm sorulamadı: ${it.message}") }
    }

    /** "Güncelle": uygulamanın Play sayfası; Play uygulaması açılamazsa tarayıcıdaki sayfa. */
    fun openStore(context: Context) {
        val id = context.packageName
        val store = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id")).setPackage(AppUpdateRule.PLAY_STORE)
        val web = Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id"))
        for (intent in listOf(store, web)) {
            if (runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess) return
        }
    }

    /** Uygulamayı kuran paket (Play: [AppUpdateRule.PLAY_STORE]); bilinmiyorsa null. */
    private fun installer(app: Context): String? = runCatching {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) app.packageManager.getInstallSourceInfo(app.packageName).installingPackageName
        else @Suppress("DEPRECATION") app.packageManager.getInstallerPackageName(app.packageName)
    }.getOrNull()
}
