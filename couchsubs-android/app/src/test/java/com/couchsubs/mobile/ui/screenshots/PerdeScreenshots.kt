// SPDX-License-Identifier: AGPL-3.0-only
// Perde ekran görüntüleri (Robolectric yerel grafik + Roborazzi): Android ekranları koyu ve açık görünümde, küçük ve büyük
// telefonda ve büyük yazı boyunda çizilir; iPhone karşılıklarıyla (Masaüstü/CouchSubs-test/perde/iphone-*.png) yan yana
// göz kontrolü içindir. Yalnız `-Pcouchsubs.screenshots=true` ile çalışır (bkz. app/build.gradle); CI'daki JVM
// testlerinde atlanır. Çıktı: app/build/outputs/roborazzi/android-<ekran>-<boy>-<görünüm>.png.
package com.couchsubs.mobile.ui.screenshots

import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.core.ShownPair
import com.couchsubs.mobile.service.LiveStatus
import com.couchsubs.mobile.settings.AppAppearance
import com.couchsubs.mobile.tv.TvBrand
import com.couchsubs.mobile.ui.AdCatalog
import com.couchsubs.mobile.ui.ScreenDimContent
import com.couchsubs.mobile.ui.CouchSubsTheme
import com.couchsubs.mobile.ui.HistoryScreen
import com.couchsubs.mobile.ui.LocalAdBand
import com.couchsubs.mobile.ui.LocalTabBar
import com.couchsubs.mobile.ui.MainScreen
import com.couchsubs.mobile.ui.PacksScreen
import com.couchsubs.mobile.ui.PhoneTab
import com.couchsubs.mobile.ui.SettingsPage
import com.couchsubs.mobile.ui.SettingsScreen
import com.couchsubs.mobile.ui.SettingsActions
import com.couchsubs.mobile.ui.SettingsPageId
import com.couchsubs.mobile.ui.SuccessOverlay
import com.couchsubs.mobile.ui.TabBarState
import com.couchsubs.mobile.ui.Tokens
import com.couchsubs.mobile.ui.TvInstallScreen
import com.couchsubs.mobile.ui.WelcomeScreen
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class PerdeScreenshots {
    private val out = File(System.getProperty("couchsubs.screenshotDir") ?: "build/outputs/roborazzi")

    @Before
    fun setUp() = ScreenshotServices.install()

    private fun shoot(name: String, tab: PhoneTab? = PhoneTab.HOME, ad: Boolean = true, content: @Composable () -> Unit) {
        val sizes = listOf("kucuk" to "tr-w360dp-h640dp-xhdpi", "buyuk" to "tr-w412dp-h915dp-xxhdpi")
        for ((size, qualifiers) in sizes) for (dark in listOf(true, false)) {
            RuntimeEnvironment.setQualifiers("+$qualifiers")
            RuntimeEnvironment.setFontScale(1f)
            render(name, size, dark, tab, ad, content)
        }
        // Büyük yazı (Dinamik yazı karşılığı) koyu görünümde: %130 iki telefonda, %200 (Android'in en büyüğü) iki telefonda.
        for ((size, qualifiers) in sizes) for (scale in listOf(1.3f, 2f)) {
            RuntimeEnvironment.setQualifiers("+$qualifiers")
            RuntimeEnvironment.setFontScale(scale)
            render(name, "$size-yazi${(scale * 100).toInt()}", true, tab, ad, content)
        }
        RuntimeEnvironment.setFontScale(1f)
    }

    private fun render(name: String, size: String, dark: Boolean, tab: PhoneTab?, ad: Boolean, content: @Composable () -> Unit) {
        Tokens.appearance = if (dark) AppAppearance.DARK else AppAppearance.LIGHT
        captureRoboImage(File(out, "android-$name-$size-${if (dark) "koyu" else "acik"}.png").path) {
            CouchSubsTheme {
                CompositionLocalProvider(LocalTabBar provides tab?.let { TabBarState(it) { } }, LocalAdBand provides ad) {
                    Box(Modifier.fillMaxSize()) { content() }
                }
            }
        }
    }

    private fun home(status: LiveStatus = LiveStatus()) = @Composable {
        MainScreen(status = status, onStart = {}, onStop = {}, onPhoneView = {}, onTarget = {}, onPairing = {}, onPacks = {},
            onProfile = {}, onSettings = {}, onHome = false)
    }

    @Test fun ana() = shoot("ana") { home()() }

    private fun live(connectedTvs: Int = 1) = LiveStatus(running = true, streaming = true, startedAt = System.currentTimeMillis() - 250_000,
        connectedTvs = connectedTvs, engineLabel = "Ücretsiz", packInUse = "GTA V", recent = listOf(
            ShownPair("You forgot a thousand things every day, pal.", "Her gün bin şeyi unutuyorsun dostum.", "paket", totalMs = 420, ocrMs = 38),
            ShownPair("Make sure this is one of 'em.", "Bunun da onlardan biri olduğundan emin ol.", "motor"),
            ShownPair("Let's go.", "Gidelim.", "paket"),
        ), packLines = 2, shownLines = 3)

    @Test fun canli() = shoot("canli", ad = false) { home(live())() }

    /** Altyazı hem TV'de hem telefonda: alt bölümde bütün yardımcı düğmeler. */
    @Test fun canliIkisi() {
        Services.settings.target = com.couchsubs.mobile.settings.SubtitleTarget.BOTH
        shoot("canli-ikisi", ad = false) { home(live())() }
    }

    /** TV uygulaması bağlı değil: uyarı ekranın üstünde. */
    @Test fun canliTvYok() = shoot("canli-tv-yok", ad = false) { home(live(connectedTvs = 0))() }

    /** Bağlantı gelmedi: yeniden bağlanma durdu, hata ve günlük düğmesi. */
    @Test fun canliHata() = shoot("canli-hata", ad = false) {
        home(LiveStatus(running = true, streaming = false, startedAt = System.currentTimeMillis() - 250_000, gaveUp = true,
            notLiveSince = System.currentTimeMillis() - 200_000, phase = "PS5'e bağlanılıyor…",
            error = "PS5'e ulaşılamıyor. PS5'in açık ve aynı ağda olduğunu denetleyin."))()
    }

    /** "Ekranı Karart" (#1584): karartılmış ekran (çok soluk "Dokununca açılır" yazısı). */
    @Test fun karartma() = shoot("karartma", null, ad = false) {
        ScreenDimContent(com.couchsubs.mobile.core.ScreenDimmer.HINT_SPOTS[0]) {}
    }

    @Test fun ayarlar() = shoot("ayarlar", PhoneTab.SETTINGS) {
        SettingsScreen(onBack = null, actions = SettingsActions())
    }

    @Test fun ceviri() = shoot("ayarlar-ceviri", PhoneTab.SETTINGS) { page(SettingsPageId.TRANSLATION) }

    @Test fun altyazi() = shoot("ayarlar-altyazi", PhoneTab.SETTINGS) { page(SettingsPageId.SUBTITLES) }

    @Test fun okuma() = shoot("ayarlar-okuma", PhoneTab.SETTINGS) { page(SettingsPageId.READING) }

    @Test fun cihazlar() = shoot("ayarlar-cihazlar", PhoneTab.SETTINGS) { page(SettingsPageId.DEVICES) }

    @Test fun uygulama() = shoot("ayarlar-uygulama", PhoneTab.SETTINGS) { page(SettingsPageId.APP) }

    @Test fun gelismis() = shoot("ayarlar-gelismis", PhoneTab.SETTINGS) { page(SettingsPageId.ADVANCED) }

    /** Ayarlar sayfalarının tam boyu (uzun ekran, koyu): önce/sonra karşılaştırması için tek görüntü. */
    @Test fun ayarlarTamBoy() {
        tall("tam-kok") { SettingsScreen(onBack = null, actions = SettingsActions()) }
        for (item in SettingsPageId.entries) tall("tam-${item.name.lowercase()}") { page(item) }
        tall("tam-paketler") { PacksScreen(onBack = {}, packInUse = null) }
    }

    @Composable private fun page(item: SettingsPageId) = SettingsPage(item, onBack = {}, onOpen = {}, actions = SettingsActions())

    /** Altyazı telefonda: Türkçenin Yeri ve Zemin Genişliği soluk, nedeni altında; TV girişi de öyle. */
    @Test fun telefondaGecersizAyarlar() {
        Services.settings.target = com.couchsubs.mobile.settings.SubtitleTarget.PHONE
        tall("tam-subtitles-telefonda") { page(SettingsPageId.SUBTITLES) }
        tall("tam-devices-telefonda") { page(SettingsPageId.DEVICES) }
        Services.settings.target = com.couchsubs.mobile.settings.SubtitleTarget.TV
        Services.settings.tvName = null
        Services.settings.installedTv = null
        tall("tam-devices-tv-yok") { page(SettingsPageId.DEVICES) }
        Services.settings.console = null
        tall("tam-devices-konsol-yok") { page(SettingsPageId.DEVICES) }
    }

    /** Sürüm satırlarının bütün hâlleri: uygulama sürümü ve TV uygulaması. */
    @Test fun surumSatirlari() = shoot("surum-satirlari", PhoneTab.SETTINGS, ad = false) {
        com.couchsubs.mobile.ui.ScreenScaffold(top = { com.couchsubs.mobile.ui.TopBar("Ayarlar") }) {
            for (state in com.couchsubs.mobile.update.AppUpdateState.entries) com.couchsubs.mobile.ui.AppVersionTile("beta.135", state)
            com.couchsubs.mobile.ui.Tile {
                com.couchsubs.mobile.ui.VersionRow("TV Uygulaması", "0.9.150", com.couchsubs.mobile.ui.VersionStatus.UP_TO_DATE, "Yeniden Kur")
                com.couchsubs.mobile.ui.VersionRow("TV Uygulaması", "0.9.140", com.couchsubs.mobile.ui.VersionStatus.UPDATE, "Güncelle")
                com.couchsubs.mobile.ui.VersionRow("TV Uygulaması", null, com.couchsubs.mobile.ui.VersionStatus.NOT_INSTALLED, "Kur")
            }
        }
    }

    /** Aynı sayfalar en büyük yazı boyunda (%200): kesilme, taşma ve üst üste binme denetimi. */
    @Test fun ayarlarTamBoyBuyukYazi() {
        for ((name, content) in listOf<Pair<String, @Composable () -> Unit>>("kok" to { SettingsScreen(onBack = null, actions = SettingsActions()) }) +
            SettingsPageId.entries.map { item -> item.name.lowercase() to @Composable { page(item) } }) {
            RuntimeEnvironment.setQualifiers("+tr-w360dp-h7000dp-hdpi")
            RuntimeEnvironment.setFontScale(2f)
            render("tam-$name", "uzun-yazi200", true, PhoneTab.SETTINGS, false, content)
        }
        RuntimeEnvironment.setFontScale(1f)
    }

    private fun tall(name: String, content: @Composable () -> Unit) {
        RuntimeEnvironment.setQualifiers("+tr-w412dp-h3600dp-xhdpi")
        RuntimeEnvironment.setFontScale(1f)
        render(name, "uzun", true, PhoneTab.SETTINGS, false, content)
    }

    @Test fun gecmis() {
        Services.addToHistory("Are you listening to me?", "Dinliyor musun beni?", "paket")
        Services.addToHistory("We need to move. Now.", "Gitmemiz lazım. Hemen.", "motor")
        shoot("gecmis", PhoneTab.HISTORY) { HistoryScreen(onBack = null) }
    }

    @Test fun paketler() = shoot("paketler", PhoneTab.SETTINGS) { PacksScreen(onBack = {}, packInUse = null) }

    /** Kapak rafı (paket listesi testte zaman uyumsuz yüklenir; raf ve kapaklar burada doğrudan çizilir). */
    @Test fun paketRafi() = shoot("paket-rafi", PhoneTab.SETTINGS) {
        com.couchsubs.mobile.ui.ScreenScaffold(top = { com.couchsubs.mobile.ui.TopBar("Oyun paketleri", onBack = {}) }) {
            com.couchsubs.mobile.ui.CoverShelf("Kurulu paketler") {
                listOf("Call of Duty: Modern Warfare (2019)", "Marvel's Spider-Man: Miles Morales", "Red Dead Redemption 2", "Dead Island 2",
                    "Grand Theft Auto V", "Mafia: The Old Country").forEachIndexed { index, title ->
                    androidx.compose.foundation.layout.Column {
                        com.couchsubs.mobile.ui.GameCover(title, if (index == 0) "Oynanıyor" else "Kurulu", selected = index == 0)
                        androidx.compose.material3.Text("12 bin satır", color = Tokens.Color.secondary, style = Tokens.Type.captionNumeric)
                    }
                }
            }
            com.couchsubs.mobile.ui.Tile {
                com.couchsubs.mobile.ui.CoverStack(listOf("Grand Theft Auto V", "Red Dead Redemption 2", "Mafia"))
            }
            com.couchsubs.mobile.ui.SuccessMoment("Paket kuruldu", "Grand Theft Auto V · 190 bin satır")
        }
    }

    @Test fun tvKurulum() = shoot("tv-kurulum", null, ad = false) { TvInstallScreen(onBack = {}) }

    /** Android TV / Google TV kurulumu (22 Ara): önerilen yol TV'nin Play Store'u, hata ayıklama ikinci yol. */
    @Test fun tvKurulumAndroidTv() {
        Services.settings.tvInstallBrand = TvBrand.ANDROID_TV
        shoot("tv-kurulum-android-tv", null, ad = false) { TvInstallScreen(onBack = {}) }
    }

    @Test fun karsilama() = shoot("karsilama", null, ad = false) { WelcomeScreen {} }

    /**
     * Tablet (iPad karşılığı): yatay ve dik geniş pencerede ekranlar ortada sınırlı sütunda (Tokens.Layout), sekme çubuğu
     * dar. Telefon görüntüleri değişmez.
     */
    @Test fun tablet() {
        val screens: List<Triple<String, PhoneTab?, @Composable () -> Unit>> = listOf(
            Triple("ana", PhoneTab.HOME, home()),
            Triple("ayarlar", PhoneTab.SETTINGS, @Composable { SettingsScreen(onBack = null, actions = SettingsActions()) }),
            Triple("ayarlar-ceviri", PhoneTab.SETTINGS, @Composable { page(SettingsPageId.TRANSLATION) }),
            Triple("paketler", PhoneTab.SETTINGS, @Composable { PacksScreen(onBack = {}, packInUse = null) }),
            Triple("tv-kurulum", null, @Composable { TvInstallScreen(onBack = {}) }),
        )
        for ((size, qualifiers) in listOf("tablet-yatay" to "tr-sw800dp-w1280dp-h800dp-land-xhdpi", "tablet-dik" to "tr-sw800dp-w800dp-h1280dp-port-xhdpi")) {
            RuntimeEnvironment.setQualifiers("+$qualifiers")
            RuntimeEnvironment.setFontScale(1f)
            for ((name, tab, content) in screens) render(name, size, true, tab, name != "tv-kurulum", content)
        }
    }

    /**
     * "Bu telefonda" altyazısı tablette (#1903; Galaxy Tab A9+ yatay): büyük yazı, uzun çeviri, yukarı taşınmış altyazı
     * ekrana sığar, altı kesilmez; altyazı yokken ipucu görünür.
     */
    @Test fun telefondaAltyazi() {
        val long = "Ajan Kemunawa beni bu büyük kokain anlaşmasına ve her şeye getiriyorlar. Sonunda adam da geliyor ve konuşuyoruz."
        RuntimeEnvironment.setQualifiers("+tr-sw800dp-w1280dp-h800dp-land-xhdpi")
        RuntimeEnvironment.setFontScale(1f)
        for ((name, current, offset) in listOf(Triple("uzun-yukari", long, -0.15f), Triple("uzun", long, 0f), Triple("bos", "", 0f))) {
            Tokens.appearance = AppAppearance.DARK
            captureRoboImage(File(out, "android-telefonda-altyazi-$name.png").path) {
                CouchSubsTheme(forceDark = true) {
                    Box(Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Color.Black).padding(Tokens.Space.screen)) {
                        com.couchsubs.mobile.ui.PhoneSubtitleStack(previous = null, current = current, showHint = current.isEmpty(),
                            style = Tokens.Type.subtitleLandscape, scale = 2.8f, offset = offset,
                            color = androidx.compose.ui.graphics.Color.White, speakerColors = false, wholeLine = false)
                    }
                }
            }
        }
    }

    @Test fun basari() = shoot("basari") {
        home()()
        SuccessOverlay("Eşleşti", "PS5-002")
    }
}
