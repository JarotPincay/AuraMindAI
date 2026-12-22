package com.auramind.auramind_mobile

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.AlarmClock
import android.os.Build
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var victoriaDetector: VictoriaDetector? = null
    private var deviceCalendar: DeviceCalendar? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/on_device_speech",
        ).setMethodCallHandler { call, result ->
            if (call.method != "isAvailable") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val available = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
            result.success(available)
        }
        val wakeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/wake_word",
        )
        val detector = VictoriaDetector(applicationContext, wakeChannel)
        victoriaDetector = detector
        wakeChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                    PackageManager.PERMISSION_GRANTED
                ) detector.start(result)
                else result.error("permission_denied", "Permiso de micrófono requerido.", null)
                "stop" -> detector.stop(result)
                else -> result.notImplemented()
            }
        }
        val calendar = DeviceCalendar(this)
        deviceCalendar = calendar
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/calendar",
        ).setMethodCallHandler(calendar::handle)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/schedule",
        ).setMethodCallHandler { call, result ->
            val title = call.argument<String>("title")?.take(120).orEmpty()
            val intent = when (call.method) {
                "alarm" -> {
                    val hour = call.argument<Int>("hour")
                    val minute = call.argument<Int>("minute")
                    if (hour != null && hour in 0..23 && minute != null && minute in 0..59) {
                        Intent(AlarmClock.ACTION_SET_ALARM)
                            .putExtra(AlarmClock.EXTRA_HOUR, hour)
                            .putExtra(AlarmClock.EXTRA_MINUTES, minute)
                            .putExtra(AlarmClock.EXTRA_MESSAGE, title)
                            .putExtra(AlarmClock.EXTRA_SKIP_UI, false)
                    } else null
                }
                "timer" -> call.argument<Int>("seconds")?.takeIf { it in 1..86400 }?.let {
                    Intent(AlarmClock.ACTION_SET_TIMER)
                        .putExtra(AlarmClock.EXTRA_LENGTH, it)
                        .putExtra(AlarmClock.EXTRA_MESSAGE, title)
                        .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            if (intent == null) {
                result.error("invalid_schedule", "La fecha o duración ya no es válida.", null)
                return@setMethodCallHandler
            }
            try {
                startActivity(intent)
                result.success(null)
            } catch (_: ActivityNotFoundException) {
                result.error("no_schedule_app", "Android no tiene una aplicación compatible.", null)
            } catch (_: SecurityException) {
                result.error("schedule_permission", "Android no permitió abrir esta función.", null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        deviceCalendar?.onPermissions(requestCode, grantResults)
    }

    override fun onStop() {
        victoriaDetector?.stop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        victoriaDetector?.close()
        victoriaDetector = null
        deviceCalendar?.close()
        deviceCalendar = null
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/calendar",
        ).setMethodCallHandler(null)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/wake_word",
        ).setMethodCallHandler(null)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/schedule",
        ).setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
