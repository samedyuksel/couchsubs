// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import com.couchsubs.mobile.xbox.XboxChannels
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** "Telefonda oyna" (#1922): telefondaki kumandanın PS5 (libchiaki) ve Xbox biçimleri. iPhone GamepadInputTests ile aynı. */
class GamepadInputTest {
    @Test
    fun idleMapsToNothing() {
        assertEquals(ChiakiPad(0, 0, 0, 0, 0, 0, 0), GamepadMapping.chiaki(GamepadState.IDLE))
        assertEquals(0, GamepadMapping.xboxButtons(GamepadState.IDLE))
    }

    @Test
    fun faceButtonsKeepTheirPlaceOnBothConsoles() {
        val state = GamepadState(GamepadButtons.SOUTH or GamepadButtons.EAST or GamepadButtons.WEST or GamepadButtons.NORTH)
        assertEquals(GamepadMapping.CHIAKI_CROSS or GamepadMapping.CHIAKI_MOON or GamepadMapping.CHIAKI_BOX or GamepadMapping.CHIAKI_PYRAMID,
            GamepadMapping.chiaki(state).buttons)
        assertEquals(16 or 32 or 64 or 128, GamepadMapping.xboxButtons(state))
    }

    @Test
    fun everyButtonHasItsOwnChiakiBit() {
        val bits = (0 until 16).map { GamepadMapping.chiaki(GamepadState(1 shl it)).buttons }
        assertEquals(16, bits.toSet().size)
        assertTrue(bits.all { Integer.bitCount(it) == 1 })
        assertEquals(1 shl 4, GamepadMapping.chiaki(GamepadState(GamepadButtons.DPAD_LEFT)).buttons)
        assertEquals(1 shl 6, GamepadMapping.chiaki(GamepadState(GamepadButtons.DPAD_UP)).buttons)
        assertEquals(1 shl 12, GamepadMapping.chiaki(GamepadState(GamepadButtons.MENU)).buttons)
        assertEquals(1 shl 15, GamepadMapping.chiaki(GamepadState(GamepadButtons.HOME)).buttons)
    }

    @Test
    fun xboxButtonsFollowTheCloudPlayer() {
        assertEquals(2, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.HOME)))
        assertEquals(4, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.MENU)))
        assertEquals(8, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.VIEW)))
        assertEquals(2048, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.DPAD_RIGHT)))
        assertEquals(32768, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.RIGHT_STICK)))
        assertEquals(8, GamepadMapping.xboxButtons(GamepadState(GamepadButtons.TOUCHPAD)))
    }

    @Test
    fun chiakiStickYIsInvertedAndClamped() {
        val pad = GamepadMapping.chiaki(GamepadState(leftX = 1f, leftY = 1f, rightX = -2f, rightY = -0.5f))
        assertEquals(32767, pad.leftX)
        assertEquals(-32767, pad.leftY)
        assertEquals(-32767, pad.rightX)
        assertEquals(16384, pad.rightY)
        assertEquals(0, GamepadMapping.axis(Float.NaN))
    }

    @Test
    fun triggers() {
        val pad = GamepadMapping.chiaki(GamepadState(leftTrigger = 1f, rightTrigger = 0.5f))
        assertEquals(255, pad.l2)
        assertEquals(128, pad.r2)
        assertEquals(65535, GamepadMapping.xboxTrigger(1f))
        assertEquals(0, GamepadMapping.xboxTrigger(-1f))
    }

    @Test
    fun xboxPacketCarriesTheWholeState() {
        val state = GamepadState(GamepadButtons.SOUTH or GamepadButtons.HOME, leftX = 0.5f, leftY = 1f, rightX = -1f, leftTrigger = 1f)
        val packet = XboxChannels.gamepadPacket(7, 12.0, state)
        assertEquals(38, packet.size)
        val b = ByteBuffer.wrap(packet).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(2, b.getShort(0).toInt())
        assertEquals(1, packet[14].toInt())
        assertEquals(0, packet[15].toInt())
        assertEquals(16 or 2, b.getShort(16).toInt() and 0xffff)
        assertEquals(16384, b.getShort(18).toInt())
        assertEquals(32767, b.getShort(20).toInt())
        assertEquals(-32767, b.getShort(22).toInt())
        assertEquals(0, b.getShort(24).toInt())
        assertEquals(65535, b.getShort(26).toInt() and 0xffff)
        assertEquals(0, b.getShort(28).toInt())
        // Eski boşta dokunuşu paketi aynı kalır.
        assertArrayEquals(XboxChannels.gamepadPacket(7, 12.0, XboxChannels.IDLE_PULSE_LEFT_THUMB_X),
            XboxChannels.gamepadPacket(7, 12.0, GamepadState(leftX = XboxChannels.IDLE_PULSE_LEFT_THUMB_X / 32767f)))
    }

    @Test
    fun playNote() {
        assertEquals(PlayOnPhoneNote.WAITING_FOR_PICTURE, PlayOnPhoneNote.of(streaming = false, controllerConnected = true))
        assertEquals(PlayOnPhoneNote.CONNECT_CONTROLLER, PlayOnPhoneNote.of(streaming = true, controllerConnected = false))
        assertEquals(PlayOnPhoneNote.NONE, PlayOnPhoneNote.of(streaming = true, controllerConnected = true))
    }
}
