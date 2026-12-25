// SPDX-License-Identifier: AGPL-3.0-only
// Vitrin görüntüleri: Google Play kaydı ve README için, uygulamanın kendi ekranlarından (tasarım panosu değil). Türkçe ve
// İngilizce, koyu tema, reklam bandı ve tanıtım yok; konsol ve TV bağlı, çeviri sürüyor. Oyun karesi, oyun kapağı, marka logosu
// ve gerçek kişisel veri yok: cümleler deneme modununki (DemoScript, bizim yazdığımız), oyun ve paket adları gerçek, adresler örnek
// (192.168.1.x). Ekranlar ve adlar iPhone'daki scripts/ios-screenshots.sh ile aynı.
//
// Kullanım (couchsubs-android klasöründe; oyun paketleri gerekmez, ağa bağlanılmaz):
//   gradle -Pcouchsubs.skipNative=true -Pcouchsubs.versionName=0.1.0 -Pcouchsubs.screenshots=true \
//     testDebugUnitTest --tests '*VitrinScreenshots*'
// Çıktı: app/build/outputs/vitrin/<telefon|tablet7|tablet10|readme>/NN-ad-<tr|en>.png. Play klasörüne koymak için
// `swift scripts/make-play-mobile-assets.swift` (docs/play-store-mobile.md §3).
package com.couchsubs.mobile.ui.screenshots

import android.app.Application
import android.os.PowerManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.core.graphics.Insets
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import com.couchsubs.mobile.R
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.core.DemoScript
import com.couchsubs.mobile.core.GamePackLibrary
import com.couchsubs.mobile.core.ShownPair
import com.couchsubs.mobile.core.SpeakerColors
import com.couchsubs.mobile.remoteplay.ConsoleInfo
import com.couchsubs.mobile.remoteplay.RegisteredConsole
import com.couchsubs.mobile.service.LiveState
import com.couchsubs.mobile.service.LiveStatus
import com.couchsubs.mobile.settings.AppAppearance
import com.couchsubs.mobile.settings.SubtitleTarget
import com.couchsubs.mobile.tv.FoundTv
import com.couchsubs.mobile.tv.InstalledTv
import com.couchsubs.mobile.tv.TvBrand
import com.couchsubs.mobile.ui.CouchSubsTheme
import com.couchsubs.mobile.ui.LocalAdBand
import com.couchsubs.mobile.ui.LocalSampleLines
import com.couchsubs.mobile.ui.LocalTabBar
import com.couchsubs.mobile.ui.MainScreen
import com.couchsubs.mobile.ui.PacksScreen
import com.couchsubs.mobile.ui.PairScreen
import com.couchsubs.mobile.ui.PhoneSubtitleActivity
import com.couchsubs.mobile.ui.PhoneTab
import com.couchsubs.mobile.ui.PsnLoginScreen
import com.couchsubs.mobile.ui.SettingsActions
import com.couchsubs.mobile.ui.SettingsPage
import com.couchsubs.mobile.ui.SettingsPageId
import com.couchsubs.mobile.ui.SettingsScreen
import com.couchsubs.mobile.ui.TabBarState
import com.couchsubs.mobile.ui.TargetScreen
import com.couchsubs.mobile.ui.Tokens
import com.couchsubs.mobile.update.AppUpdate
import com.couchsubs.mobile.update.AppUpdateState
import com.github.takahirom.roborazzi.captureRoboImage
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class VitrinScreenshots {
    @get:Rule val compose = createEmptyComposeRule()
    private val out = File("build/outputs/vitrin")

    private val console = RegisteredConsole("192.168.1.103", "PS5-002", ByteArray(16), ByteArray(16))

    /**
     * Görüntü boyları (en × boy, nokta sıklığı): Play telefon 1080×1920, 7 inç 1224×2176, 10 inç 2560×1440 (hepsi 9:16 ya da
     * 16:9); README telefonu bugünkü telefon oranında 1080×2340.
     */
    private enum class Size(val folder: String, val qualifiers: String, val wide: String) {
        PHONE("telefon", "w432dp-h768dp-port-400dpi", "w768dp-h432dp-land-400dpi"),
        TABLET7("tablet7", "sw612dp-w612dp-h1088dp-port-xhdpi", "sw612dp-w1088dp-h612dp-land-xhdpi"),
        TABLET10("tablet10", "sw720dp-w1280dp-h720dp-land-xhdpi", "sw720dp-w1280dp-h720dp-land-xhdpi"),
        README("readme", "w432dp-h936dp-port-400dpi", "w936dp-h432dp-land-400dpi"),
    }

    private enum class Language(val code: String, val tvName: String) { TR("tr", "Salon TV"), EN("en", "Living Room TV") }

    private companion object {
        /** Tanınmış oyun (dört platformun vitrininde aynı). */
        const val GAME = "Grand Theft Auto VI"
        const val TV_HOST = "192.168.1.50"
    }

    @Before
    fun setUp() {
        ScreenshotServices.install()
        Tokens.blur = true
        val app = ApplicationProvider.getApplicationContext<Application>()
        // Pil kısıtı uyarısı görünmesin (gerçek telefonda kısıtlama kaldırılmış hâl).
        Shadows.shadowOf(app.getSystemService(PowerManager::class.java)).setIgnoringBatteryOptimizations(app.packageName, true)
        Services.settings.settingsLayoutNoticeSeen = true
        Services.settings.console = console
        Tokens.appearance = AppAppearance.DARK
        // Uygulama sürümü satırı: Play'den güncel (gerçekte Play'in yanıtından gelir).
        @Suppress("UNCHECKED_CAST")
        (AppUpdate::class.java.getDeclaredField("flow").apply { isAccessible = true }.get(AppUpdate) as MutableStateFlow<AppUpdateState>)
            .value = AppUpdateState.UP_TO_DATE
    }

    private fun prepare(language: Language, target: SubtitleTarget = SubtitleTarget.TV) {
        val settings = Services.settings
        settings.tvName = language.tvName
        settings.installedTv = InstalledTv(TvBrand.LG, TV_HOST, version = "0.9.150")
        settings.target = target
        settings.lastSessionMs = 102 * 60_000L
    }

    /** Örnek konuşma, en yenisi başta: deneme modunun satırları, iki konuşanla. */
    private val lines = listOf(2, 1, 0, 6, 4, 9).mapIndexed { index, line ->
        val speaker = if (index % 2 == 0) "Lucia" else "Jason"
        DemoScript.lines[line].let {
            ShownPair("$speaker: ${it.english}", "$speaker: ${it.turkish}", if (index == 3) "motor" else "paket", ocrMs = 41, totalMs = 180)
        }
    }

    /** Altyazı önizlemesinin örnek satırları (Ayarlar › Altyazı). */
    private val preview = listOf("Jason" to DemoScript.lines[5].turkish.substringBefore(" Burada"), "Lucia" to DemoScript.lines[2].turkish,
        "Cal" to DemoScript.lines[6].turkish)

    /** Paketler sayfası: yayındaki paketlerin adı ve satır sayısı (paketler depoda yok; Mac, Windows ve iPhone vitriniyle aynı). */
    private val packs = listOf(Triple("gta-6", GAME, 683_718), Triple("red-dead-redemption-2", "Red Dead Redemption 2", 195_421),
        Triple("gta-v", "Grand Theft Auto V", 190_566), Triple("call-of-duty-modern-warfare-2019", "Call of Duty: Modern Warfare (2019)", 51_130),
        Triple("assassins-creed-shadows", "Assassin's Creed Shadows", 39_615), Triple("elden-ring", "Elden Ring + Shadow of the Erdtree", 37_951),
        Triple("mafia-the-old-country", "Mafia: The Old Country", 18_064), Triple("hogwarts-legacy", "Hogwarts Legacy", 8_621))

    private fun live(language: Language) = LiveStatus(running = true, streaming = true, startedAt = System.currentTimeMillis() - 1_452_000,
        connectedTvs = 1, engineLabel = if (language == Language.TR) "Ücretsiz" else "Free", game = GAME, packInUse = GAME,
        recent = lines, packLines = 212, shownLines = 238)

    private fun home(status: LiveStatus) = @Composable {
        MainScreen(status = status, onStart = {}, onStop = {}, onPhoneView = {}, onTarget = {}, onPairing = {}, onPacks = {},
            onProfile = {}, onSettings = {}, onHome = false)
    }

    private fun file(size: Size, name: String, language: Language) = File(File(out, size.folder), "$name-${language.code}.png").path

    /** [content]'i verilen boyda çizer; [ready] ekranın dolmasını (liste, örnek arama) bekler ya da örnek veri girer. */
    private fun shoot(size: Size, name: String, language: Language, tab: PhoneTab?, ready: () -> Unit = {}, content: @Composable () -> Unit) {
        RuntimeEnvironment.setQualifiers("+${language.code}-${size.qualifiers}")
        ActivityScenario.launch(ComponentActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                WindowCompat.setDecorFitsSystemWindows(activity.window, false)
                activity.setContent {
                    CouchSubsTheme {
                        CompositionLocalProvider(LocalTabBar provides tab?.let { TabBarState(it) { } }, LocalAdBand provides false,
                            LocalSampleLines provides preview) {
                            Box(Modifier.fillMaxSize()) { content() }
                        }
                    }
                }
            }
            margins(scenario)
            ready()
            compose.waitForIdle()
            compose.onRoot().captureRoboImage(file(size, name, language))
        }
    }

    /** Durum çubuğu çizilmediğinden içerik üst ve alt kenara yapışmasın: gerçek telefondaki gibi, yalnız daha küçük pay. */
    private fun <T : ComponentActivity> margins(scenario: ActivityScenario<T>) {
        compose.waitForIdle()
        scenario.onActivity { activity ->
            val density = activity.resources.displayMetrics.density
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.systemBars(), Insets.of(0, (16 * density).toInt(), 0, (8 * density).toInt())).build()
            activity.window.decorView.dispatchApplyWindowInsets(insets.toWindowInsets())
        }
        compose.waitForIdle()
    }

    private fun each(vararg sizes: Size, action: (Size, Language) -> Unit) {
        for (size in sizes) for (language in Language.entries) action(size, language)
    }

    @Test fun ceviriSuruyor() = each(*Size.entries.toTypedArray()) { size, language ->
        prepare(language)
        shoot(size, "02-ceviri-suruyor", language, PhoneTab.HOME, content = home(live(language)))
    }

    /** Altyazı bu telefonda ya da tablette, yatay: uygulamanın asıl işi (gerçek PhoneSubtitleActivity). */
    @Test fun altyaziEkrani() = each(*Size.entries.toTypedArray()) { size, language ->
        prepare(language, SubtitleTarget.BOTH)
        // Tablette yazı, iki parmakla büyütülmüş gibi: uzaktan okunur boy.
        Services.settings.phoneSubtitleScale = if (size == Size.TABLET10) 1.6f else 1f
        // Konuşan renkleri çeviri sırasında öğrenilir; örnekte iki konuşan.
        lines.forEach { SpeakerColors.session.color(it.source.substringBefore(':')) }
        LiveState.update { live(language).copy(previous = lines[1].translation, current = lines[0].translation) }
        RuntimeEnvironment.setQualifiers("+${language.code}-${size.wide}")
        ActivityScenario.launch(PhoneSubtitleActivity::class.java).use { scenario ->
            margins(scenario)
            compose.onRoot().captureRoboImage(file(size, "03-altyazi-ekrani", language))
        }
        LiveState.update { LiveStatus() }
    }

    @Test fun ana() = each(*Size.entries.toTypedArray()) { size, language ->
        prepare(language)
        shoot(size, "01-ana", language, PhoneTab.HOME, content = home(LiveStatus()))
    }

    @Test fun paketler() = each(Size.PHONE, Size.README) { size, language ->
        prepare(language)
        shoot(size, "04-paketler", language, PhoneTab.SETTINGS, ready = {
            compose.waitUntil(30_000) { compose.onAllNodesWithText(packs[1].second).fetchSemanticsNodes().isNotEmpty() }
        }) { PacksScreen(onBack = {}, packInUse = null, installed = { packs.map { (id, title, entries) -> GamePackLibrary.Info(id, title, entries, true) } }) }
    }

    @Test fun ayarlarAltyazi() = each(*Size.entries.toTypedArray()) { size, language ->
        prepare(language)
        // Telefonda sayfanın başı yalnız "Altyazıyı Göster"; görüntüde önizleme ve ayarları görünsün ("Görünüm" kartı üstte).
        shoot(size, "06-ayarlar-altyazi", language, PhoneTab.SETTINGS, ready = {
            if (size != Size.TABLET7) {
                val app = ApplicationProvider.getApplicationContext<Application>()
                val density = app.resources.displayMetrics.density
                val top = compose.onNodeWithText(app.getString(R.string.ss_look)).fetchSemanticsNode().boundsInRoot.top - 92 * density
                compose.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, top) }
                compose.waitForIdle()
            }
        }) {
            SettingsPage(SettingsPageId.SUBTITLES, onBack = {}, onOpen = {}, actions = SettingsActions())
        }
    }

    @Test fun ayarlar() = each(Size.PHONE, Size.README) { size, language ->
        prepare(language)
        shoot(size, "05-ayarlar", language, PhoneTab.SETTINGS) { SettingsScreen(onBack = null, actions = SettingsActions()) }
    }

    @Test fun konsolEslestirme() = each(Size.PHONE, Size.README) { size, language ->
        prepare(language)
        Services.settings.console = null
        shoot(size, "07-konsol-eslestirme", language, null, ready = {
            compose.waitUntil(10_000) { compose.onAllNodesWithText(console.name, substring = true).fetchSemanticsNodes().isNotEmpty() }
            compose.onNode(hasSetTextAction()).performTextInput("48213907")
        }) {
            PairScreen(search = { listOf(ConsoleInfo(console.host, console.name, isAwake = true, target = com.couchsubs.mobile.remoteplay.ConsoleTarget.PS5_1)) }) {}
        }
        Services.settings.console = console
    }

    /** Yalnız README ve site: kurulumun ikinci PSN hesabı adımı. */
    @Test fun psnGirisi() = each(Size.README) { size, language ->
        prepare(language)
        shoot(size, "09-psn-girisi", language, null) { PsnLoginScreen(onBack = {}, onSkip = {}) {} }
    }

    @Test fun altyaziHedefi() = each(Size.PHONE, Size.README) { size, language ->
        prepare(language)
        shoot(size, "08-altyazi-hedefi", language, null, ready = {
            compose.waitUntil(10_000) { compose.onAllNodesWithText(language.tvName).fetchSemanticsNodes().isNotEmpty() }
        }) {
            TargetScreen(search = { listOf(FoundTv(language.tvName, TV_HOST, TvBrand.LG)) }) {}
        }
    }
}
