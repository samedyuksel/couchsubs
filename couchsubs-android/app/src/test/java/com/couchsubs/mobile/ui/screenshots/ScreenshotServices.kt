// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui.screenshots

import android.app.Application
import androidx.test.core.app.ApplicationProvider
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.remoteplay.RegisteredConsole
import com.couchsubs.mobile.settings.AppSettings
import com.couchsubs.mobile.tv.TvBrand
import com.couchsubs.mobile.ui.Tokens
import java.io.File

/**
 * Ekran görüntüsü testlerinin ortak ortamı: Services.init ağ, Firebase ve Meta'yı da kurar; görüntü için yalnız ayarlar ve
 * klasörler yeter. Örnek konsol eşli, TV seçili, tur ve tanıtım kapalı.
 */
internal object ScreenshotServices {
    fun install() {
        FakeAndroidKeyStore.install()
        val app = ApplicationProvider.getApplicationContext<Application>()
        setField("settings", AppSettings(app))
        setField("importedPacksDirectory", File(app.filesDir, "packs-imported"))
        setField("application", app)
        runCatching {
            val server = Services::class.java.getDeclaredMethod("getPackServer").apply { isAccessible = true }.invoke(Services)
            setField("packStore", com.couchsubs.mobile.packs.PackStore(File(app.filesDir, "packs-remote"),
                server as com.couchsubs.mobile.packs.PackServer, bundledHashes = { emptyMap() }))
        }
        val settings = Services.settings
        settings.tourShown = true
        settings.welcomeSeen = true
        settings.startupSound = false
        settings.console = RegisteredConsole("192.168.1.103", "PS5-002", ByteArray(16), ByteArray(16))
        settings.accountId = ByteArray(8) { 1 }
        settings.tvName = "Salon TV"
        settings.tvInstallBrand = TvBrand.LG
        Tokens.forcedMotion = false
        Tokens.blur = false
    }

    private fun setField(name: String, value: Any) {
        val field = Services::class.java.getDeclaredField(name)
        field.isAccessible = true
        field.set(Services, value)
    }
}
