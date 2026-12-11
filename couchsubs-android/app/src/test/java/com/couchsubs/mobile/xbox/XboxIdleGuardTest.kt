// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.xbox

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Xbox boşta koruması (#1826). Ortak deneme dosyası fixtures/xbox-idle-guard.json (core/Tests/CouchSubsCoreTests/Fixtures
 * kopyası; Mac/iPhone XboxIdleGuardTests ve Windows scripts/xbox-idle-guard.test.js aynı dosyayı okur).
 */
class XboxIdleGuardTest {
    @Test fun pulsesMatchFixture() {
        val stream = javaClass.classLoader!!.getResourceAsStream("fixtures/xbox-idle-guard.json")!!
        val cases = JSONObject(stream.bufferedReader(Charsets.UTF_8).readText()).getJSONArray("cases")
        assertTrue(cases.length() > 0)
        for (i in 0 until cases.length()) {
            val item = cases.getJSONObject(i)
            val guard = XboxIdleGuard()
            val pulses = mutableListOf<Double>()
            val events = item.getJSONArray("events")
            for (j in 0 until events.length()) {
                val event = events.getJSONObject(j)
                val at = event.getDouble("at")
                val pulse = when {
                    event.has("start") -> { guard.start(at); false }
                    event.has("tick") -> guard.tick(at)
                    event.has("warning") -> guard.warning(at, if (event.isNull("warning")) null else event.getInt("warning"))
                    event.has("focused") -> guard.focus(event.getBoolean("focused"), at)
                    else -> false
                }
                if (pulse) pulses += at
            }
            val expected = item.getJSONArray("pulses").let { list -> (0 until list.length()).map { list.getDouble(it) } }
            assertEquals(item.getString("name"), expected, pulses)
        }
    }

    @Test fun titleFocusIsReadFromTitleInfo() {
        // #1826/#1717 günlüklerindeki ileti: boşta uyarısından 0,1-0,3 sn sonra.
        val lost = "{\"content\":\"{\\\"focused\\\":false,\\\"state\\\":4,\\\"titleaumid\\\":\\\"RockstarGamesInc.28872443D20A7_k2ss7vbb13xte!GTAO\\\",\\\"titleid\\\":\\\"7952987a\\\"}\"," +
            "\"cv\":\"a.1\",\"id\":\"{1B2C}\",\"target\":\"/streaming/properties/titleinfo\",\"type\":\"Message\"}"
        assertEquals(false, XboxChannels.titleFocus(lost))
        assertEquals(true, XboxChannels.titleFocus(lost.replace("false", "true")))
        assertNull(XboxChannels.titleFocus("{\"content\":\"{\\\"layoutId\\\":\\\"\\\"}\",\"target\":\"/streaming/touchcontrols/showlayoutv2\",\"type\":\"Message\"}"))
        assertNull(XboxChannels.titleFocus("{\"type\":\"HandshakeAck\"}"))
        assertNull(XboxChannels.titleFocus("bozuk"))
    }
}
