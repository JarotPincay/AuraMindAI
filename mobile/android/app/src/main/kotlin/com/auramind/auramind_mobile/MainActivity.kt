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

    private var pendingAudio: MethodChannel.Result? = null
    private val pickAudio = 4831

    private fun shareWhatsApp(intent: Intent, result: MethodChannel.Result) {
        try {
            startActivity(intent.setPackage("com.whatsapp"))
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.error("unavailable", "Instala WhatsApp para compartir.", null)
        } catch (_: SecurityException) {
            result.error("permission", "Android no permitió compartir el contenido.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != pickAudio) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingAudio ?: return
        pendingAudio = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(false)
            return
        }
        val mime = try {
            if (uri.scheme == "content") contentResolver.getType(uri) else null
        } catch (_: SecurityException) { null }
        if (mime == null || !mime.startsWith("audio/")) {
            result.error("invalid", "Selecciona un archivo de audio accesible.", null)
            return
        }
        shareAudio(uri, mime, result)
    }

    private fun shareAudio(uri: android.net.Uri, mime: String, result: MethodChannel.Result) {
        shareWhatsApp(Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = android.content.ClipData.newRawUri("Audio", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }, result)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.auramind.auramind_mobile/whatsapp"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "text" -> {
                    val text = call.argument<String>("text")?.trim()
                    if (text.isNullOrEmpty()) {
                        result.error("empty", "Escribe un mensaje.", null)
                    } else {
                        shareWhatsApp(Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }, result)
                    }
                }
                "recording" -> {
                    val name = call.argument<String>("name").orEmpty()
                    val file = java.io.File(cacheDir, "whatsapp/$name")
                    if (!name.matches(Regex("[0-9]+[.]m4a")) || file.length() == 0L) {
                        result.error("invalid", "No se encontró la grabación.", null)
                    } else {
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            this, "$packageName.voicefiles", file
                        )
                        shareAudio(uri, "audio/mp4", result)
                    }
                }
                "audio" -> {
                    if (pendingAudio != null) {
                        result.error("busy", "Hay una selección en curso.", null)
                        return@setMethodCallHandler
                    }
                    pendingAudio = result
                    try {
                        startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).apply {
                            type = "audio/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        }, pickAudio)
                    } catch (_: ActivityNotFoundException) {
                        pendingAudio = null
                        result.error("unavailable", "No hay un selector de audio.", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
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
