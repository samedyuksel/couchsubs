// SPDX-License-Identifier: AGPL-3.0-only
// TV uygulamasını kurmak bir iki dakika sürer. İş ekranın kapsamında yürüyordu: geri basılınca ya da sistem ekranı kapatınca
// yarıda kesiliyor, TV'ye kurulmuş uygulamanın kaydı yazılmadığı için telefon TV'yi tanımıyordu. Artık uygulama kapsamında
// yürür; ekran yalnız durumu gösterir ve geri dönülünce kaldığı yerden sürer.
package com.couchsubs.mobile.ui

import android.app.Activity
import android.content.Context
import android.os.PowerManager
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import com.couchsubs.mobile.tv.TvBrand
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** Aynı anda en çok bir kurulum yürütür; [brand] süren ya da sonucu henüz görülmemiş kurulumun markasıdır. */
internal class TvInstallRunner(private val scope: CoroutineScope) {
    private var job: Job? = null
    var brand: TvBrand? = null
        private set
    val running: Boolean get() = job?.isActive == true

    /** Kurulumu başlatır; süren kurulum varsa hiçbir şey yapmaz (false). */
    fun start(brand: TvBrand, work: suspend () -> Unit): Boolean {
        if (running) return false
        this.brand = brand
        job = scope.launch { work() }
        return true
    }

    /** Sonuç görüldü ve ekrandan çıkıldı. */
    fun seen() {
        if (!running) brand = null
    }
}

internal object TvInstallFlow {
    private val runner = TvInstallRunner(CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate))
    /** Takılan kurulum işlemciyi sonsuza dek açık tutmasın: Samsung girişi (10 dk) ve kurulum bu süreye sığar. */
    private const val WAKE_MS = 15 * 60_000L

    val brand: TvBrand? get() = runner.brand
    val running: Boolean get() = runner.running

    fun start(context: Context, brand: TvBrand, work: suspend () -> Unit) {
        val power = context.applicationContext.getSystemService(PowerManager::class.java)
        runner.start(brand) {
            // Ekran kapanınca işlemci uyursa TV bağlantısı kopar.
            val lock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CouchSubs:tvinstall")?.apply {
                setReferenceCounted(false)
                acquire(WAKE_MS)
            }
            try {
                work()
            } finally {
                lock?.release()
            }
        }
    }

    fun seen() = runner.seen()
}

/**
 * Bir markanın kurulum formu: ekrandan çıkılıp dönülünce de yaşayan durum ve adres. [idle] başlangıç durumudur; kurulum
 * sürmüyorken ekrandan çıkılınca form boşalır, bir sonraki açılış temiz başlar.
 */
internal open class TvInstallForm<S : Any>(private val idle: S, private val isWorking: (S) -> Boolean) {
    var state by mutableStateOf(idle)
    var address by mutableStateOf("")
    /** TV'de bu kimlikle başka bir uygulama var: kaldırılıp kurulsun mu diye sorulur (onaysız kaldırılmaz). */
    var foreignDialog by mutableStateOf(false)
    val working: Boolean get() = isWorking(state)

    /** Ekran açıldı: [keep] (süren ya da sonucu görülmemiş kurulum) ise form olduğu gibi kalır, yoksa [initial] adresiyle başlar. */
    fun open(initial: String, keep: Boolean) {
        if (keep || working) return
        state = idle
        foreignDialog = false
        address = initial
    }

    /** Ekrandan çıkıldı. */
    open fun close() {
        if (working) return
        state = idle
        foreignDialog = false
        address = ""
    }
}

/** Ekran kapanınca (döndürme değil) görülmüş sonucu bırakır; kurulum sürerken ekranın kendiliğinden kapanmasını önler. */
@Composable
internal fun TvInstallFormEffect(form: TvInstallForm<*>) {
    val activity = LocalContext.current as? Activity
    val view = LocalView.current
    DisposableEffect(form) {
        onDispose {
            if (activity?.isChangingConfigurations != true) {
                form.close()
                TvInstallFlow.seen()
            }
        }
    }
    DisposableEffect(view, form.working) {
        view.keepScreenOn = form.working
        onDispose { view.keepScreenOn = false }
    }
}
