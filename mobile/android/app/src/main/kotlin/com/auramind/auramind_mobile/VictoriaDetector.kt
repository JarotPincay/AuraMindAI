package com.auramind.auramind_mobile

import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

internal class VictoriaDetector(
    private val context: Context,
    private val channel: MethodChannel,
) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var model: Model? = null
    private val sampleRate = 16000
    @Volatile private var generation = 0
    private var closed = false

    fun start(result: MethodChannel.Result) {
        val request = ++generation
        worker.execute {
            try {
                if (request == generation) {
                    val localModel = model ?: Model(unpackModel().absolutePath).also { model = it }
                    if (request == generation) {
                        listen(localModel, request, result)
                    } else {
                        main.post { result.success(false) }
                    }
                } else {
                    main.post { result.success(false) }
                }
            } catch (_: Exception) {
                main.post { result.error("wake_unavailable", "No se pudo iniciar la detección local.", null) }
            }
        }
    }

    fun stop(result: MethodChannel.Result? = null) {
        ++generation
        if (closed) {
            result?.success(null)
            return
        }
        worker.execute {
            main.post { result?.success(null) }
        }
    }

    fun close() {
        if (closed) return
        stop()
        closed = true
        worker.execute { model?.close() }
        worker.shutdown()
    }

    @android.annotation.SuppressLint("MissingPermission")
    private fun listen(localModel: Model, request: Int, result: MethodChannel.Result) {
        val channelConfig = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val bufferSize = AudioRecord.getMinBufferSize(sampleRate, channelConfig, encoding)
        check(bufferSize > 0)
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            sampleRate, channelConfig, encoding, maxOf(bufferSize, 6400),
        )
        var echoCanceler: AcousticEchoCanceler? = null
        var started = false
        try {
            check(recorder.state == AudioRecord.STATE_INITIALIZED)
            if (AcousticEchoCanceler.isAvailable()) {
                echoCanceler = runCatching {
                    AcousticEchoCanceler.create(recorder.audioSessionId)
                }.getOrNull()
                runCatching { echoCanceler?.enabled = true }
            }
            Recognizer(localModel, sampleRate.toFloat(), "[\"victoria\",\"historia\",\"memoria\",\"[unk]\"]").use { recognizer ->
                recognizer.setWords(true)
                recorder.startRecording()
                check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                val samples = ShortArray(sampleRate / 10)
                started = true
                main.post { result.success(request == generation) }
                while (request == generation) {
                    val count = recorder.read(samples, 0, samples.size)
                    check(count >= 0)
                    if (count > 0 && recognizer.acceptWaveForm(samples, count)
                        && isWakeWord(recognizer.result)
                    ) {
                        main.post {
                            if (request == generation) channel.invokeMethod("detected", null)
                        }
                        break
                    }
                }
            }
        } catch (error: Exception) {
            if (!started) throw error
            main.post {
                if (request == generation) channel.invokeMethod("error", null)
            }
        } finally {
            if (recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) recorder.stop()
            echoCanceler?.release()
            recorder.release()
        }
    }

    private fun isWakeWord(hypothesis: String): Boolean {
        val json = runCatching { JSONObject(hypothesis) }.getOrNull() ?: return false
        val word = json.optJSONArray("result")?.optJSONObject(0) ?: return false
        return json.optString("text") == "victoria" && word.optDouble("conf", 0.0) >= 0.85
    }

    private fun unpackModel(): File {
        val directory = File(context.noBackupFilesDir, "vosk-model-small-es-0.42")
        val ready = File(directory, ".unpacked")
        if (ready.isFile) return directory
        directory.mkdirs()
        val root = directory.canonicalPath + File.separator
        context.assets.open("vosk-model-small-es-0.42.zip").use { asset ->
            ZipInputStream(asset).use { zip ->
                generateSequence { zip.nextEntry }.forEach { entry ->
                    val path = entry.name.substringAfter('/', "")
                    if (path.isNotEmpty()) {
                        val target = File(directory, path).canonicalFile
                        check(target.path.startsWith(root))
                        if (entry.isDirectory) target.mkdirs() else {
                            target.parentFile?.mkdirs()
                            target.outputStream().use { zip.copyTo(it) }
                        }
                    }
                    zip.closeEntry()
                }
            }
        }
        ready.createNewFile()
        return directory
    }
}
