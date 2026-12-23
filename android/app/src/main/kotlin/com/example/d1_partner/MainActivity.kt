package com.example.d1_partner

import android.hardware.input.InputManager
import android.view.KeyEvent
import android.view.MotionEvent
import com.qyrobot.sdk.QyRobotPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var sticks: LogitechSticks? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The default plugin uses the local Go2 dialog. Never embed provider secrets.
        flutterEngine.plugins.add(QyRobotPlugin())
        sticks = LogitechSticks(
            getSystemService(INPUT_SERVICE) as InputManager,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (hasWindowFocus() && sticks?.buttons?.handle(event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (hasWindowFocus() && sticks?.handle(event) == true) return true
        return super.dispatchGenericMotionEvent(event)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) sticks?.resume() else sticks?.interrupt()
    }

    override fun onPause() {
        sticks?.interrupt()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        sticks?.dispose()
        sticks = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
