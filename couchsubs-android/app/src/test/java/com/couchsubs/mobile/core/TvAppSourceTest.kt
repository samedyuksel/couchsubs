// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import com.couchsubs.mobile.tv.android.AndroidTvInstaller
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809). Ortak deneme dosyası fixtures/tv-app-source.json
 * (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac/iPhone ve Windows aynı dosyayı okur).
 */
class TvAppSourceTest {
    private val fixture = javaClass.classLoader!!.getResourceAsStream("fixtures/tv-app-source.json")!!
        .bufferedReader().use { JSONObject(it.readText()) }

    private fun cases(name: String): List<JSONObject> = fixture.getJSONArray(name).let { list -> (0 until list.length()).map(list::getJSONObject) }
        .also { assertTrue(name, it.isNotEmpty()) }
    private fun JSONObject.text(key: String) = if (isNull(key)) null else getString(key)
    private fun JSONObject.flag(key: String) = if (isNull(key)) null else getBoolean(key)
    private fun source(name: String) = TvAppSource.Source.valueOf(name.uppercase())

    @Test fun constants() {
        assertEquals(fixture.getString("minPlayVersion"), TvAppSource.MIN_PLAY_VERSION)
        val unmarked = fixture.getJSONArray("unmarkedPlayVersions")
        assertEquals((0 until unmarked.length()).map(unmarked::getString).toSet(), TvAppSource.UNMARKED_PLAY_VERSIONS)
    }

    @Test fun sources() = cases("sources").forEach {
        val known = TvAppSource.Known(it.flag("knownPlay"), it.text("knownVersion"))
        assertEquals(it.getString("name"), source(it.getString("source")), TvAppSource.of(it.getString("version"), it.flag("evidence"), known))
    }

    @Test fun decisions() = cases("decisions").forEach {
        val version = it.getString("version")
        val bundled = it.getString("bundled")
        val source = source(it.getString("source"))
        assertEquals(it.getString("name"), it.getBoolean("suggests"), TvAppSource.suggestsUpdate(version, bundled, source))
        assertEquals(it.getString("name"), it.getString("log"), TvAppSource.logLine(version, bundled, source))
    }

    @Test fun latestForTheTvPanel() = cases("latest").forEach {
        val platform = it.text("platform")?.let { code -> TvAppPlatform.entries.first { entry -> entry.code == code } }
        assertEquals(it.getString("name"), it.getString("latest"), TvAppSource.latestFor(platform, it.getString("version"),
            it.getBoolean("reportsPlay"), it.getString("bundled"), TvAppSource.Known(it.flag("knownPlay"), it.text("knownVersion"))))
    }

    @Test fun profileNumbers() = cases("users").forEach {
        assertEquals(it.getString("output"), it.text("user"), AndroidTvInstaller.userFromOutput(it.getString("output")))
    }
}
