// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import com.couchsubs.mobile.core.GamepadButtons
import com.couchsubs.mobile.core.GamepadState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Telefonda oyna" (#1922): Android kumanda girdisi ortak duruma doğru çevrilir, yalnız değişince gönderilir. */
class GamepadReaderTest {
    private val sent = mutableListOf<GamepadState>()
    private val reader = GamepadReader { sent += it }

    @Test
    fun buttonsPressAndRelease() {
        assertTrue(reader.key(KeyEvent.KEYCODE_BUTTON_A, true))
        assertTrue(reader.key(KeyEvent.KEYCODE_BUTTON_START, true))
        assertEquals(GamepadButtons.SOUTH or GamepadButtons.MENU, reader.state.buttons)
        reader.key(KeyEvent.KEYCODE_BUTTON_A, false)
        assertEquals(GamepadButtons.MENU, reader.state.buttons)
        assertEquals(3, sent.size)
    }

    @Test
    fun otherKeysAreNotTaken() {
        assertFalse(reader.key(KeyEvent.KEYCODE_VOLUME_UP, true))
        assertTrue(sent.isEmpty())
    }

    @Test
    fun sticksFlipYAndIgnoreTheDeadZone() {
        reader.axes { axis ->
            when (axis) {
                MotionEvent.AXIS_X -> 0.5f
                MotionEvent.AXIS_Y -> -1f // yukarı
                MotionEvent.AXIS_Z -> 0.05f // ölü bölge
                MotionEvent.AXIS_RZ -> 1f
                MotionEvent.AXIS_RTRIGGER -> 0.75f
                else -> 0f
            }
        }
        val state = reader.state
        assertEquals(0.5f, state.leftX)
        assertEquals(1f, state.leftY)
        assertEquals(0f, state.rightX)
        assertEquals(-1f, state.rightY)
        assertEquals(0.75f, state.rightTrigger)
        // Aynı değerler yeniden gönderilmez.
        val count = sent.size
        reader.axes { axis -> when (axis) { MotionEvent.AXIS_X -> 0.5f; MotionEvent.AXIS_Y -> -1f; MotionEvent.AXIS_RZ -> 1f; MotionEvent.AXIS_RTRIGGER -> 0.75f; else -> 0f } }
        assertEquals(count, sent.size)
    }

    @Test
    fun hatBecomesDpadAndDigitalTriggersCount() {
        reader.axes { axis -> if (axis == MotionEvent.AXIS_HAT_Y) -1f else if (axis == MotionEvent.AXIS_HAT_X) 1f else 0f }
        assertEquals(GamepadButtons.DPAD_UP or GamepadButtons.DPAD_RIGHT, reader.state.buttons)
        reader.key(KeyEvent.KEYCODE_BUTTON_L2, true)
        assertEquals(1f, reader.state.leftTrigger)
    }

    @Test
    fun releaseSendsIdle() {
        reader.key(KeyEvent.KEYCODE_BUTTON_B, true)
        reader.release()
        assertEquals(GamepadState.IDLE, reader.state)
        assertEquals(GamepadState.IDLE, sent.last())
    }

    @Test
    fun onlyGamepadSourcesCount() {
        assertTrue(GamepadReader.isGamepad(InputDevice.SOURCE_GAMEPAD or InputDevice.SOURCE_KEYBOARD))
        assertTrue(GamepadReader.isGamepad(InputDevice.SOURCE_JOYSTICK))
        assertFalse(GamepadReader.isGamepad(InputDevice.SOURCE_TOUCHSCREEN))
    }
}
