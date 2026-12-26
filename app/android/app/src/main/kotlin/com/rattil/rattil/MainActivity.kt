package com.rattil.rattil

import android.content.Context
import android.content.Intent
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
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
