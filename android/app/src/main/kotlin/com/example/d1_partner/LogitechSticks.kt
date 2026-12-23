package com.example.d1_partner

import android.hardware.input.InputManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs

/** The integrated GR0006 controller reports X/Y and Z/RZ. RZ has no movement action. */
class LogitechSticks(
    private val inputs: InputManager,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler, InputManager.InputDeviceListener {
    val buttons = GamepadButtons(messenger)
    private val channel = EventChannel(messenger, "cn.qyrobot.remotecontrol/sticks")
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var id: Int? = null
    private var x = 0.0
    private var y = 0.0
    private var z = 0.0
    private var valid = true
    private val centered get() = maxOf(abs(x), abs(y), abs(z)) < 0.05

    init {
        channel.setStreamHandler(this)
        inputs.registerInputDeviceListener(this, handler)
    }

    // Android only reports changes. Renew a held stick while the UI thread and
    // the same input device are present. The Flutter side expires lost renewals.
    private val renew = object : Runnable {
        override fun run() {
            val deviceId = id ?: return
            if (inputs.getInputDevice(deviceId) == null) interrupt() else emit()
        }
    }

    private fun emit() {
        handler.removeCallbacks(renew)
        val listener = sink ?: return
        if (!valid) {
            listener.success(null)
            return
        }
        listener.success(listOf(System.currentTimeMillis(), x, y, z))
        if (!centered) handler.postDelayed(renew, 70)
    }

    fun handle(event: MotionEvent): Boolean {
        if (!event.isFromSource(InputDevice.SOURCE_JOYSTICK)) return false
        val pad = event.device ?: return false
        val integrated = pad.vendorId == 0x046d && pad.productId == 0x0af9
        if (!integrated) {
            return event.action == MotionEvent.ACTION_MOVE && buttons.handleHat(event)
        }
        if (event.action != MotionEvent.ACTION_MOVE ||
            SystemClock.uptimeMillis() - event.eventTime > 250L) {
            interrupt()
            return true
        }
        if (id != null && id != pad.id) interrupt()
        id = pad.id
        x = event.getAxisValue(MotionEvent.AXIS_X).toDouble()
        y = event.getAxisValue(MotionEvent.AXIS_Y).toDouble()
        z = event.getAxisValue(MotionEvent.AXIS_Z).toDouble()
        valid = x.isFinite() && y.isFinite() && z.isFinite()
        emit()
        buttons.handleHat(event)
        return true
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        // Don't replay a stick already deflected before opening the control page.
        if (valid && centered) emit() else events.success(null)
    }

    override fun onCancel(arguments: Any?) {
        handler.removeCallbacks(renew)
        sink = null
    }

    fun interrupt() {
        buttons.interrupt()
        handler.removeCallbacks(renew)
        if (!centered) valid = false
        sink?.success(null)
    }

    fun resume() {
        if (valid && centered) emit()
    }

    override fun onInputDeviceRemoved(deviceId: Int) {
        buttons.removed(deviceId)
        if (id == deviceId) {
            id = null
            interrupt()
        }
    }

    override fun onInputDeviceChanged(deviceId: Int) = onInputDeviceRemoved(deviceId)
    override fun onInputDeviceAdded(deviceId: Int) = Unit

    fun dispose() {
        interrupt()
        buttons.dispose()
        sink = null
        inputs.unregisterInputDeviceListener(this)
        channel.setStreamHandler(null)
    }
}
