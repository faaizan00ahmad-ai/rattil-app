package com.rattil.rattil

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.EventChannel
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity (a FlutterActivity) shares its engine with the Quran
// player's background service, so recitation goes on when the app is left.
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLockScreenIfRinging(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        showOverLockScreenIfRinging(intent)
    }

    // The Fajr alarm's full-screen intent (the alarm plugin's RING action):
    // show over the lock screen and turn the screen on straight away, before
    // Flutter starts. Only while that alarm's own notification is showing,
    // so no other app can open Rattil over the lock screen. The plugin turns
    // both off again when the alarm stops.
    private fun showOverLockScreenIfRinging(intent: Intent?) {
        if (intent?.action != "com.gdelataillade.alarm.action.RING") return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return
        val id = intent.getIntExtra("alarmId", -1)
        val fajr = (id in 7301..7307) || id == 7310
        if (!fajr) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.activeNotifications.none { it.id == id }) return
        setShowWhenLocked(true)
        setTurnScreenOn(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Fajr alarm (R6-4): Android 14+ asks the person to allow
        // "full-screen notifications"; without it the alarm is only a
        // notification and does not open over the lock screen.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rattil/alarm").setMethodCallHandler { call, result ->
            when (call.method) {
                "canUseFullScreenIntent" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    result.success(if (Build.VERSION.SDK_INT >= 34) nm.canUseFullScreenIntent() else true)
                }
                "openFullScreenIntentSettings" -> {
                    try {
                        val i = if (Build.VERSION.SDK_INT >= 34) {
                            Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName"))
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Opens an installed app by its package name (the Google Meet app):
        // some phones (Xiaomi) show an empty "Open with" list for a plain
        // meet.google.com address, so the app is started directly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rattil/apps").setMethodCallHandler { call, result ->
            if (call.method != "launchPackage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val packages = call.argument<List<String>>("packages") ?: emptyList()
            for (p in packages) {
                val intent = packageManager.getLaunchIntentForPackage(p) ?: continue
                try {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                    return@setMethodCallHandler
                } catch (e: Exception) {
                    // Try the next package.
                }
            }
            result.success(false)
        }

        // The Qibla compass: Android's rotation vector fuses the gyroscope
        // with the magnetometer and accelerometer, so the heading is steady
        // while the hand moves. Sends [azimuth from magnetic north in
        // degrees, accuracy 0-3]; nothing if the phone has no such sensor.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "rattil/heading").setStreamHandler(object : EventChannel.StreamHandler {
            private var listener: SensorEventListener? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
                val sensor = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
                if (sensor == null) {
                    events.endOfStream()
                    return
                }
                val r = FloatArray(9)
                val o = FloatArray(3)
                var accuracy = 3
                val l = object : SensorEventListener {
                    override fun onSensorChanged(e: SensorEvent) {
                        SensorManager.getRotationMatrixFromVector(r, e.values)
                        SensorManager.getOrientation(r, o)
                        val deg = (Math.toDegrees(o[0].toDouble()) + 360.0) % 360.0
                        events.success(listOf(deg, accuracy))
                    }

                    override fun onAccuracyChanged(s: Sensor, a: Int) {
                        accuracy = a
                    }
                }
                listener = l
                sm.registerListener(l, sensor, SensorManager.SENSOR_DELAY_UI)
            }

            override fun onCancel(arguments: Any?) {
                val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
                listener?.let { sm.unregisterListener(it) }
                listener = null
            }
        })
    }
}
