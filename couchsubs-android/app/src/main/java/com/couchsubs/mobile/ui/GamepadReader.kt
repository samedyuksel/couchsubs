// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import com.couchsubs.mobile.core.GamepadButtons
import com.couchsubs.mobile.core.GamepadState
import kotlin.math.abs

/**
 * "Telefonda oyna" (#1922): telefona Bluetooth ile bağlı kumandanın Android girdisini (KeyEvent düğmeleri, MotionEvent
 * eksenleri) ortak [GamepadState]'e çevirir. Durum değişince [onChange] çağrılır (konsola giden tek yer). iPhone'da
 * GameController ile aynı eşleme (GamepadLink.swift).
 */
class GamepadReader(private val onChange: (GamepadState) -> Unit) {
    var state = GamepadState.IDLE
        private set

    /** Eksenlerden gelen yön tuşu (HAT); düğme olarak gelen yön tuşlarıyla birleşir. */
    private var hatButtons = 0
    private var keyButtons = 0
    /** Dijital L2/R2 düğmesi (ekseni olmayan kumandalar). */
    private var digitalL2 = false
    private var digitalR2 = false
    private var axisL2 = 0f
    private var axisR2 = 0f

    companion object {
        /** Çubuk ölü bölgesi: kumandanın ortadaki titreşimi konsola gitmesin. */
        const val DEAD_ZONE = 0.08f

        fun button(keyCode: Int): Int = when (keyCode) {
            KeyEvent.KEYCODE_BUTTON_A -> GamepadButtons.SOUTH
            KeyEvent.KEYCODE_BUTTON_B -> GamepadButtons.EAST
            KeyEvent.KEYCODE_BUTTON_X -> GamepadButtons.WEST
            KeyEvent.KEYCODE_BUTTON_Y -> GamepadButtons.NORTH
            KeyEvent.KEYCODE_BUTTON_L1 -> GamepadButtons.LEFT_SHOULDER
            KeyEvent.KEYCODE_BUTTON_R1 -> GamepadButtons.RIGHT_SHOULDER
            KeyEvent.KEYCODE_BUTTON_THUMBL -> GamepadButtons.LEFT_STICK
            KeyEvent.KEYCODE_BUTTON_THUMBR -> GamepadButtons.RIGHT_STICK
            KeyEvent.KEYCODE_BUTTON_START -> GamepadButtons.MENU
            KeyEvent.KEYCODE_BUTTON_SELECT -> GamepadButtons.VIEW
            KeyEvent.KEYCODE_BUTTON_MODE -> GamepadButtons.HOME
            KeyEvent.KEYCODE_DPAD_UP -> GamepadButtons.DPAD_UP
            KeyEvent.KEYCODE_DPAD_DOWN -> GamepadButtons.DPAD_DOWN
            KeyEvent.KEYCODE_DPAD_LEFT -> GamepadButtons.DPAD_LEFT
            KeyEvent.KEYCODE_DPAD_RIGHT -> GamepadButtons.DPAD_RIGHT
            else -> 0
        }

        /** Kumanda girdisi mi (Bluetooth kumanda; dokunmatik ekran ve klavye değil). */
        fun isGamepad(source: Int): Boolean =
            source and InputDevice.SOURCE_GAMEPAD == InputDevice.SOURCE_GAMEPAD ||
                source and InputDevice.SOURCE_JOYSTICK == InputDevice.SOURCE_JOYSTICK

        fun stick(value: Float): Float = if (value.isNaN() || abs(value) < DEAD_ZONE) 0f else value.coerceIn(-1f, 1f)
    }

    /** Düğme basıldı/bırakıldı; kumandanın düğmesiyse true (olay tüketilir). */
    fun key(keyCode: Int, down: Boolean): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BUTTON_L2 || keyCode == KeyEvent.KEYCODE_BUTTON_R2) {
            if (keyCode == KeyEvent.KEYCODE_BUTTON_L2) digitalL2 = down else digitalR2 = down
            publish()
            return true
        }
        val bit = button(keyCode)
        if (bit == 0) return false
        keyButtons = if (down) keyButtons or bit else keyButtons and bit.inv()
        publish()
        return true
    }

    /** Eksenler ([axis] MotionEvent eksen numarasıyla değer verir; Android'de Y aşağı artı). */
    fun axes(axis: (Int) -> Float) {
        val leftX = stick(axis(MotionEvent.AXIS_X))
        val leftY = -stick(axis(MotionEvent.AXIS_Y))
        val rightX = stick(axis(MotionEvent.AXIS_Z))
        val rightY = -stick(axis(MotionEvent.AXIS_RZ))
        axisL2 = maxOf(axis(MotionEvent.AXIS_LTRIGGER), axis(MotionEvent.AXIS_BRAKE)).takeUnless { it.isNaN() } ?: 0f
        axisR2 = maxOf(axis(MotionEvent.AXIS_RTRIGGER), axis(MotionEvent.AXIS_GAS)).takeUnless { it.isNaN() } ?: 0f
        val hatX = axis(MotionEvent.AXIS_HAT_X)
        val hatY = axis(MotionEvent.AXIS_HAT_Y)
        hatButtons = (if (hatX < -0.5f) GamepadButtons.DPAD_LEFT else 0) or (if (hatX > 0.5f) GamepadButtons.DPAD_RIGHT else 0) or
            (if (hatY < -0.5f) GamepadButtons.DPAD_UP else 0) or (if (hatY > 0.5f) GamepadButtons.DPAD_DOWN else 0)
        publish(leftX, leftY, rightX, rightY)
    }

    /** Kumanda koptu ya da ekran kapandı: bırakılmış durum gider (basılı kalan düğme olmasın). */
    fun release() {
        keyButtons = 0
        hatButtons = 0
        digitalL2 = false
        digitalR2 = false
        axisL2 = 0f
        axisR2 = 0f
        publish(0f, 0f, 0f, 0f)
    }

    private fun publish(leftX: Float = state.leftX, leftY: Float = state.leftY, rightX: Float = state.rightX, rightY: Float = state.rightY) {
        val next = GamepadState(keyButtons or hatButtons, leftX, leftY, rightX, rightY,
            if (digitalL2) 1f else axisL2.coerceIn(0f, 1f), if (digitalR2) 1f else axisR2.coerceIn(0f, 1f))
        if (next == state) return
        state = next
        onChange(next)
    }
}
