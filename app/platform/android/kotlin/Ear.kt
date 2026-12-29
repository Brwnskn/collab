package com.bsquared.collabrater

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.sqrt

/**
 * CollabRater's own ear. It never opens anyone else's window.
 * "hear" records one thing the user says and gives the sound to the app, which turns it into words with the user's own AI key.
 * "listen" is for users without such a key: the device turns the voice into words, without a window, and alone where it can.
 * Nothing is ever written to the device.
 */
class Ear(private val activity: Activity) {
    companion object {
        const val PERMISSION = 7104
        private const val RATE = 16000
        private const val FRAME = 320 // 20 milliseconds
    }

    private var waiting: MethodChannel.Result? = null
    private var then: (() -> Unit)? = null
    private var recognizer: SpeechRecognizer? = null

    /** Which listening this is, so one that was stopped can't answer later. */
    @Volatile private var turn = 0

    fun hear(result: MethodChannel.Result) = start(result) { record(turn) }

    fun listen(language: String?, result: MethodChannel.Result) = start(result) { recognize(language) }

    private fun start(result: MethodChannel.Result, job: () -> Unit) {
        stop()
        waiting = result
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) return job()
        then = job
        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION)
    }

    fun answered(granted: Boolean) {
        val job = then ?: return
        then = null
        if (granted) job() else finish(problem = "not_allowed")
    }

    fun stop() {
        turn++
        then = null
        recognizer?.destroy()
        recognizer = null
        finish()
    }

    private fun finish(value: Any? = null, problem: String? = null) {
        val result = waiting
        waiting = null
        if (problem == null) result?.success(value) else result?.error(problem, null, null)
    }

    /** Waits up to 8 seconds for the first word, and ends after 0.9 seconds of quiet. */
    @SuppressLint("MissingPermission")
    private fun record(mine: Int) {
        val room = maxOf(AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), FRAME * 2 * 10)
        val microphone = try {
            AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, room)
        } catch (_: Exception) {
            return finish(problem = "no_microphone")
        }
        if (microphone.state != AudioRecord.STATE_INITIALIZED) {
            microphone.release()
            return finish(problem = "no_microphone")
        }
        thread {
            val sound = ByteArrayOutputStream()
            val before = ArrayDeque<ByteArray>() // The first 0.4 seconds, so no word loses its beginning.
            var floor = 0.0
            var frames = 0
            var loud = 0
            var quiet = 0
            var speaking = false
            var problem: String? = null
            try {
                microphone.startRecording()
                val part = ShortArray(FRAME)
                while (mine == turn) {
                    val got = microphone.read(part, 0, FRAME)
                    if (got <= 0) {
                        problem = "no_microphone"
                        break
                    }
                    var sum = 0.0
                    val bytes = ByteBuffer.allocate(got * 2).order(ByteOrder.LITTLE_ENDIAN)
                    for (i in 0 until got) {
                        sum += part[i].toDouble() * part[i]
                        bytes.putShort(part[i])
                    }
                    val level = sqrt(sum / got)
                    frames++
                    // How loud the room is by itself. It follows a noisier room slowly and a quieter one at once.
                    floor = if (frames == 1 || level < floor) level else floor + (level - floor) * 0.004
                    val voice = level > maxOf(250.0, floor * 2.6)
                    if (!speaking) {
                        before.addLast(bytes.array())
                        if (before.size > 20) before.removeFirst()
                        loud = if (voice) loud + 1 else maxOf(0, loud - 1)
                        if (loud >= 5) {
                            speaking = true
                            before.forEach(sound::write)
                        } else if (frames > 400) {
                            break
                        }
                    } else {
                        sound.write(bytes.array())
                        quiet = if (voice) 0 else quiet + 1
                        if (quiet >= 45 || sound.size() > RATE * 2 * 90) break
                    }
                }
            } catch (_: Exception) {
                problem = "no_microphone"
            } finally {
                try {
                    microphone.stop()
                } catch (_: Exception) {
                    // It never started.
                }
                microphone.release()
            }
            val words = if (speaking) wav(sound.toByteArray()) else null
            activity.runOnUiThread { if (mine == turn) finish(words, problem) }
        }
    }

    private fun wav(sound: ByteArray): ByteArray = ByteBuffer.allocate(44 + sound.size).order(ByteOrder.LITTLE_ENDIAN).apply {
        put("RIFF".toByteArray()).putInt(36 + sound.size).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
        putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16).put("data".toByteArray()).putInt(sound.size).put(sound)
    }.array()

    private fun recognize(language: String?) {
        val alone = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
        if (!alone && !SpeechRecognizer.isRecognitionAvailable(activity)) return finish(problem = "none")
        val mine = turn
        val helper = if (alone && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            else SpeechRecognizer.createSpeechRecognizer(activity)
        recognizer = helper
        fun done(words: String?, problem: String? = null) {
            if (mine != turn) return
            recognizer = null
            helper.destroy()
            finish(words, problem)
        }
        helper.setRecognitionListener(object : RecognitionListener {
            override fun onResults(results: Bundle?) = done(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.ifBlank { null })
            override fun onError(error: Int) = when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> done(null)
                else -> done(null, "not_ready")
            }
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rms: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partial: Bundle?) {}
            override fun onEvent(type: Int, params: Bundle?) {}
        })
        helper.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        })
    }
}
