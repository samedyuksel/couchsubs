// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import kotlin.math.roundToInt

/**
 * "Telefonda oyna" (#1922): telefona Bluetooth ile bağlı kumandanın durumu ve konsola giden biçimleri. Kumanda
 * ([com.couchsubs.mobile.ui.GamepadReader]) bu ortak duruma çevrilir; PS5/PS4'e libchiaki'nin ChiakiControllerState
 * alanları, Xbox'a `input` kanalının kumanda paketi olarak gider. iPhone'daki GamepadInput.swift ile aynı kurallar.
 */
object GamepadButtons {
    /** Çarpı / A */
    const val SOUTH = 1 shl 0
    /** Daire / B */
    const val EAST = 1 shl 1
    /** Kare / X */
    const val WEST = 1 shl 2
    /** Üçgen / Y */
    const val NORTH = 1 shl 3
    const val DPAD_UP = 1 shl 4
    const val DPAD_DOWN = 1 shl 5
    const val DPAD_LEFT = 1 shl 6
    const val DPAD_RIGHT = 1 shl 7
    const val LEFT_SHOULDER = 1 shl 8
    const val RIGHT_SHOULDER = 1 shl 9
    const val LEFT_STICK = 1 shl 10
    const val RIGHT_STICK = 1 shl 11
    /** Options / Menu (Start) */
    const val MENU = 1 shl 12
    /** Create (Share) / View (Select) */
    const val VIEW = 1 shl 13
    /** PS / Xbox (Home) */
    const val HOME = 1 shl 14
    const val TOUCHPAD = 1 shl 15
}

/** Kumandanın anlık durumu: [buttons] [GamepadButtons] bitleri; çubuklar −1…1 (X sağa, Y YUKARI artı), tetikler 0…1. */
data class GamepadState(
    val buttons: Int = 0,
    val leftX: Float = 0f, val leftY: Float = 0f,
    val rightX: Float = 0f, val rightY: Float = 0f,
    val leftTrigger: Float = 0f, val rightTrigger: Float = 0f,
) {
    companion object {
        /** Bırakılmış kumanda (bağlantı kesilince konsola bu gider: basılı kalan düğme olmasın). */
        val IDLE = GamepadState()
    }
}

/** libchiaki'nin ChiakiControllerState alanları (Y AŞAĞI artı). */
data class ChiakiPad(
    val buttons: Int, val l2: Int, val r2: Int,
    val leftX: Int, val leftY: Int, val rightX: Int, val rightY: Int,
)

object GamepadMapping {
    // libchiaki controller.h: CHIAKI_CONTROLLER_BUTTON_*
    const val CHIAKI_CROSS = 1 shl 0
    const val CHIAKI_MOON = 1 shl 1
    const val CHIAKI_BOX = 1 shl 2
    const val CHIAKI_PYRAMID = 1 shl 3
    const val CHIAKI_DPAD_LEFT = 1 shl 4
    const val CHIAKI_DPAD_RIGHT = 1 shl 5
    const val CHIAKI_DPAD_UP = 1 shl 6
    const val CHIAKI_DPAD_DOWN = 1 shl 7
    const val CHIAKI_L1 = 1 shl 8
    const val CHIAKI_R1 = 1 shl 9
    const val CHIAKI_L3 = 1 shl 10
    const val CHIAKI_R3 = 1 shl 11
    const val CHIAKI_OPTIONS = 1 shl 12
    const val CHIAKI_SHARE = 1 shl 13
    const val CHIAKI_TOUCHPAD = 1 shl 14
    const val CHIAKI_PS = 1 shl 15

    // Xbox `input` kanalı kumanda raporunun düğme bitleri (xbox-xcloud-player Input/Packet.ts).
    const val XBOX_NEXUS = 2
    const val XBOX_MENU = 4
    const val XBOX_VIEW = 8
    const val XBOX_A = 16
    const val XBOX_B = 32
    const val XBOX_X = 64
    const val XBOX_Y = 128
    const val XBOX_DPAD_UP = 256
    const val XBOX_DPAD_DOWN = 512
    const val XBOX_DPAD_LEFT = 1024
    const val XBOX_DPAD_RIGHT = 2048
    const val XBOX_LEFT_SHOULDER = 4096
    const val XBOX_RIGHT_SHOULDER = 8192
    const val XBOX_LEFT_THUMB = 16384
    const val XBOX_RIGHT_THUMB = 32768

    private val CHIAKI = listOf(
        GamepadButtons.SOUTH to CHIAKI_CROSS, GamepadButtons.EAST to CHIAKI_MOON, GamepadButtons.WEST to CHIAKI_BOX,
        GamepadButtons.NORTH to CHIAKI_PYRAMID, GamepadButtons.DPAD_LEFT to CHIAKI_DPAD_LEFT,
        GamepadButtons.DPAD_RIGHT to CHIAKI_DPAD_RIGHT, GamepadButtons.DPAD_UP to CHIAKI_DPAD_UP,
        GamepadButtons.DPAD_DOWN to CHIAKI_DPAD_DOWN, GamepadButtons.LEFT_SHOULDER to CHIAKI_L1,
        GamepadButtons.RIGHT_SHOULDER to CHIAKI_R1, GamepadButtons.LEFT_STICK to CHIAKI_L3,
        GamepadButtons.RIGHT_STICK to CHIAKI_R3, GamepadButtons.MENU to CHIAKI_OPTIONS, GamepadButtons.VIEW to CHIAKI_SHARE,
        GamepadButtons.TOUCHPAD to CHIAKI_TOUCHPAD, GamepadButtons.HOME to CHIAKI_PS,
    )

    private val XBOX = listOf(
        GamepadButtons.SOUTH to XBOX_A, GamepadButtons.EAST to XBOX_B, GamepadButtons.WEST to XBOX_X,
        GamepadButtons.NORTH to XBOX_Y, GamepadButtons.DPAD_UP to XBOX_DPAD_UP, GamepadButtons.DPAD_DOWN to XBOX_DPAD_DOWN,
        GamepadButtons.DPAD_LEFT to XBOX_DPAD_LEFT, GamepadButtons.DPAD_RIGHT to XBOX_DPAD_RIGHT,
        GamepadButtons.LEFT_SHOULDER to XBOX_LEFT_SHOULDER, GamepadButtons.RIGHT_SHOULDER to XBOX_RIGHT_SHOULDER,
        GamepadButtons.LEFT_STICK to XBOX_LEFT_THUMB, GamepadButtons.RIGHT_STICK to XBOX_RIGHT_THUMB,
        // Dokunmatik yüzey Xbox'ta yok: View'a gider.
        GamepadButtons.MENU to XBOX_MENU, GamepadButtons.VIEW to XBOX_VIEW, GamepadButtons.TOUCHPAD to XBOX_VIEW,
        GamepadButtons.HOME to XBOX_NEXUS,
    )

    /** −1…1 → −32767…32767 (sınır dışı değer kırpılır, NaN 0). */
    fun axis(value: Float): Int = if (value.isNaN()) 0 else (value.coerceIn(-1f, 1f) * 32767f).roundToInt()

    private fun trigger(value: Float, top: Int): Int = if (value.isNaN()) 0 else (value.coerceIn(0f, 1f) * top).roundToInt()

    /** PS5/PS4: libchiaki'nin kumanda durumu (Y ekseni ters: libchiaki'de aşağı artı). */
    fun chiaki(state: GamepadState): ChiakiPad {
        var buttons = 0
        for ((button, bit) in CHIAKI) if (state.buttons and button != 0) buttons = buttons or bit
        return ChiakiPad(buttons, trigger(state.leftTrigger, 255), trigger(state.rightTrigger, 255),
            axis(state.leftX), axis(-state.leftY), axis(state.rightX), axis(-state.rightY))
    }

    /** Xbox: kumanda raporunun düğme alanı. */
    fun xboxButtons(state: GamepadState): Int {
        var buttons = 0
        for ((button, bit) in XBOX) if (state.buttons and button != 0) buttons = buttons or bit
        return buttons
    }

    /** Xbox: tetik 0…65535. */
    fun xboxTrigger(value: Float): Int = trigger(value, 65535)
}

/** "Telefonda oyna" ekranının notu (iPhone ile aynı kural). */
enum class PlayOnPhoneNote {
    /** Kumanda bağlı değil: "Kumandanızı telefona Bluetooth ile bağlayın". */
    CONNECT_CONTROLLER,
    /** Konsol bağlı değil (bağlanıyor ya da koptu): görüntü bekleniyor. */
    WAITING_FOR_PICTURE,
    NONE;

    companion object {
        fun of(streaming: Boolean, controllerConnected: Boolean): PlayOnPhoneNote = when {
            !streaming -> WAITING_FOR_PICTURE
            controllerConnected -> NONE
            else -> CONNECT_CONTROLLER
        }
    }
}
