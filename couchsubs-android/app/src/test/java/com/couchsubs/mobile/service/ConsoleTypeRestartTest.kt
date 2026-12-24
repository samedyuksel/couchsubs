// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import android.app.Application
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.remoteplay.RegisteredConsole
import com.couchsubs.mobile.settings.AppSettings
import com.couchsubs.mobile.settings.ConsolePlatform
import com.couchsubs.mobile.ui.choosePlatform
import com.couchsubs.mobile.ui.screenshots.FakeAndroidKeyStore
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config

/** Çeviri sürerken konsol türü değişti: durur; yeni konsol kuruluysa eski hizmet kapandıktan sonra yeniden başlar. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class ConsoleTypeRestartTest {
    private val app: Application = ApplicationProvider.getApplicationContext()
    private lateinit var service: ServiceController<TranslationService>

    @Before
    fun setUp() {
        FakeAndroidKeyStore.install()
        Services::class.java.getDeclaredField("settings").apply { isAccessible = true }.set(Services, AppSettings(app))
        Services.settings.console = RegisteredConsole("192.168.1.103", "PS5-002", ByteArray(16), ByteArray(16))
        service = Robolectric.buildService(TranslationService::class.java).create()
    }

    @After
    fun tearDown() = LiveState.update { LiveStatus() }

    private fun nextStart(): Intent? = shadowOf(app).nextStartedService

    /** Hizmete giden "Durdur" isteği; hizmet kapanınca giden ikinci istek (yoksa null). */
    private fun change(from: ConsolePlatform, to: ConsolePlatform, demo: Boolean = false): Pair<Intent?, Intent?> {
        Services.settings.platformChoice = from
        LiveState.update { LiveStatus(running = true, demo = demo) }
        choosePlatform(app, to)
        assertEquals(to, Services.settings.platform)
        val stop = nextStart()
        assertNull("hizmet kapanmadan yeni oturum başlamaz", nextStart())
        service.destroy()
        return stop to nextStart()
    }

    @Test
    fun aReadyConsoleRestartsAfterTheOldSessionIsGone() {
        val (stop, start) = change(ConsolePlatform.XBOX, ConsolePlatform.PLAYSTATION)
        assertEquals("com.couchsubs.mobile.STOP", stop?.action)
        assertNotNull(start)
        assertNull(start?.action)
    }

    @Test
    fun aConsoleThatIsNotSetUpOnlyStops() {
        // Xbox'ta Microsoft girişi ve seçili Xbox yok: "Çeviriyi Başlat" da kapalı.
        val (stop, start) = change(ConsolePlatform.PLAYSTATION, ConsolePlatform.XBOX)
        assertEquals("com.couchsubs.mobile.STOP", stop?.action)
        assertNull(start)
    }

    @Test
    fun theSameConsoleAndTheDemoKeepRunning() {
        assertEquals(null to null, change(ConsolePlatform.PLAYSTATION, ConsolePlatform.PLAYSTATION))
        service = Robolectric.buildService(TranslationService::class.java).create()
        assertEquals(null to null, change(ConsolePlatform.XBOX, ConsolePlatform.PLAYSTATION, demo = true))
    }
}
