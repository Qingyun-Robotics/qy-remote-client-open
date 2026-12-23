package com.example.d1_partner

import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/** The GR0006 D-pad is HAT_X/Y. Other controllers may send DPAD key events. */
class GamepadButtons(messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val channel = EventChannel(messenger, "cn.qyrobot.remotecontrol/buttons")
    private var sink: EventChannel.EventSink? = null
    private var deviceId: Int? = null
    private val hats = mutableMapOf<Int, String>()
    private val held = mutableSetOf<String>()

    init {
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        interrupt()
    }

    private fun emit(id: Int, button: String, down: Boolean, time: Long) {
        val listener = sink ?: return
        if (deviceId != null && deviceId != id) return
        val age = SystemClock.uptimeMillis() - time
        if (down) {
            if (age !in 0L..250L || !held.add(button)) return
            deviceId = id
        } else {
            if (!held.remove(button)) return
            if (held.isEmpty()) deviceId = null
        }
        listener.success(listOf(System.currentTimeMillis() - age, button, down))
    }

    fun handle(event: KeyEvent): Boolean {
        if (sink == null) return false
        val device = event.device ?: return false
        if (!device.supportsSource(InputDevice.SOURCE_GAMEPAD) &&
            !device.supportsSource(InputDevice.SOURCE_JOYSTICK)) return false
        val button = when (event.keyCode) {
            KeyEvent.KEYCODE_BUTTON_A -> "a"
            KeyEvent.KEYCODE_BUTTON_B -> "b"
            KeyEvent.KEYCODE_BUTTON_X -> "x"
            KeyEvent.KEYCODE_BUTTON_Y -> "y"
            KeyEvent.KEYCODE_DPAD_UP -> "up"
            KeyEvent.KEYCODE_DPAD_DOWN -> "down"
            KeyEvent.KEYCODE_DPAD_LEFT -> "left"
            KeyEvent.KEYCODE_DPAD_RIGHT -> "right"
            else -> return false
        }
        // Android can synthesize D-pad fallback keys from an unhandled analog stick.
        if (event.flags and KeyEvent.FLAG_FALLBACK != 0) return true
        when (event.action) {
            KeyEvent.ACTION_DOWN -> if (event.repeatCount == 0 && !event.isCanceled) {
                emit(device.id, button, true, event.eventTime)
            }
            KeyEvent.ACTION_UP -> emit(device.id, button, false, event.eventTime)
        }
        // Never let A activate the focused widget or B reach Android's back action.
        return true
    }

    fun handleHat(event: MotionEvent): Boolean {
        val x = event.getAxisValue(MotionEvent.AXIS_HAT_X)
        val y = event.getAxisValue(MotionEvent.AXIS_HAT_Y)
        val active = x != 0f || y != 0f
        val previous = hats[event.deviceId]
        if (active && previous == null) {
            // Require neutral between directions. A diagonal cannot start two actions.
            val button = when {
                x == 0f && y == -1f -> "up"
                x == 0f && y == 1f -> "down"
                y == 0f && x == -1f -> "left"
                y == 0f && x == 1f -> "right"
                else -> ""
            }
            hats[event.deviceId] = button
            if (button.isNotEmpty()) emit(event.deviceId, button, true, event.eventTime)
        } else if (!active && previous != null) {
            hats.remove(event.deviceId)
            if (previous.isNotEmpty()) emit(event.deviceId, previous, false, event.eventTime)
        }
        return sink != null && (active || previous != null)
    }

    fun removed(id: Int) {
        hats.remove(id)
        if (deviceId == id) interrupt()
    }

    fun interrupt() {
        // A held D-pad must return to neutral before it can start another action.
        held.clear()
        deviceId = null
        sink?.success(null)
    }

    fun dispose() {
        sink = null
        channel.setStreamHandler(null)
    }
}
