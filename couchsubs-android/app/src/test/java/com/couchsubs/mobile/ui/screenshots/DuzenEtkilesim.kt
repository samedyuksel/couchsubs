// SPDX-License-Identifier: AGPL-3.0-only
// Ekran düzeninin dokunmayla açılan hâlleri (Robolectric + Compose testi): "Gemini Anahtarı Ekle" alanı ve "Günlüğü Gönder"
// penceresi. Ekran görüntüsü testleriyle birlikte, yalnız `-Pcouchsubs.screenshots=true` ile çalışır.
package com.couchsubs.mobile.ui.screenshots

import android.app.Application
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.settings.AppAppearance
import com.couchsubs.mobile.settings.EngineChoice
import com.couchsubs.mobile.ui.CouchSubsTheme
import com.couchsubs.mobile.ui.LocalAdBand
import com.couchsubs.mobile.ui.LogSendButton
import com.couchsubs.mobile.ui.SettingsActions
import com.couchsubs.mobile.ui.SettingsPage
import com.couchsubs.mobile.ui.SettingsPageId
import com.couchsubs.mobile.ui.Tokens
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "tr-w412dp-h915dp-xxhdpi")
class DuzenEtkilesim {
    @get:Rule val compose = createAndroidComposeRule<androidx.activity.ComponentActivity>()
    private val out = File(System.getProperty("couchsubs.screenshotDir") ?: "build/outputs/roborazzi")

    @Before fun setUp() {
        ScreenshotServices.install()
        Tokens.appearance = AppAppearance.DARK
    }

    /** Ücretsiz etkinken anahtar alanı açılır ve odaklanır; anahtar kaydedilmeden motor değişmez. */
    @Test fun anahtarEkle() {
        compose.setContent {
            CouchSubsTheme { CompositionLocalProvider(LocalAdBand provides false) { SettingsPage(SettingsPageId.TRANSLATION, {}, {}, SettingsActions()) } }
        }
        compose.onNodeWithText("Gemini Anahtarı Ekle").performScrollTo().performClick()
        compose.waitForIdle()
        compose.onNode(hasSetTextAction()).assertIsFocused()
        assertEquals(EngineChoice.FREE, Services.settings.engine)
        compose.onRoot().captureRoboImage(File(out, "android-anahtar-ekle-buyuk-koyu.png").path)
        // Öbür motora geçilir; etkin motor yine Ücretsiz.
        compose.onNodeWithText("DeepL Anahtarı Ekle").performScrollTo().performClick()
        compose.waitForIdle()
        compose.onNodeWithText("DeepL anahtarı").assertExists()
        assertEquals(EngineChoice.FREE, Services.settings.engine)
    }

    @Test fun gunluguGonder() {
        compose.setContent { CouchSubsTheme { LogSendButton() } }
        compose.onNodeWithText("Günlüğü Gönder").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Dosya Olarak Paylaş").assertExists()
        compose.onNode(isDialog()).captureRoboImage(File(out, "android-gunlugu-gonder-buyuk-koyu.png").path)
    }
}
