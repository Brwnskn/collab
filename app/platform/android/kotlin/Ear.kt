package com.bsquared.collabrater

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.sqrt

/**
 * CollabRater's own ear. It never opens anyone else's window.
 * "hear" records one thing the user says and gives the sound to the app, which turns it into words with the user's own AI key.
 * The device's own speech recognition, which on most Android devices is Google's, is not used at all.
 * Nothing is ever written to the device.
 */
class Ear(private val activity: Activity, private val onCutIn: () -> Unit = {}) {
    companion object {
        const val PERMISSION = 7104
        private const val RATE = 16000
        private const val FRAME = 320 // 20 milliseconds
    }

    private var waiting: MethodChannel.Result? = null
    private var then: (() -> Unit)? = null

    /** Which listening this is, so one that was stopped can't answer later. */
    @Volatile private var turn = 0

    /** The user tapped again: that was all. What was said until now still counts. */
    @Volatile private var enough = false

    /** With [over] an AI is speaking at the same time, and the user may cut in. It says so the moment the user does. */
    fun hear(result: MethodChannel.Result, over: Boolean = false, talk: Boolean = false) {
        // Without the device's echo filter the app would hear its own AIs and stop them. There, everyone waits for their turn as before.
        if (over && !AcousticEchoCanceler.isAvailable()) return result.success(null)
        start(result) { record(turn, over, talk) }
    }

    fun enough() {
        enough = true
    }

    private fun start(result: MethodChannel.Result, job: () -> Unit) {
        stop()
        enough = false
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
        finish()
    }

    private fun finish(value: Any? = null, problem: String? = null) {
        val result = waiting
        waiting = null
        if (problem == null) result?.success(value) else result?.error(problem, null, null)
    }

    /** Waits up to 8 seconds for the first word, or with [over] as long as the AI speaks, and ends after 0.9 seconds of quiet. In a [talk] half a second is enough. */
    @SuppressLint("MissingPermission")
    private fun record(mine: Int, over: Boolean, talk: Boolean) {
        val room = maxOf(AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), FRAME * 2 * 10)
        val microphone = try {
            AudioRecord(if (over) MediaRecorder.AudioSource.VOICE_COMMUNICATION else MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, room)
        } catch (_: Exception) {
            return finish(problem = "no_microphone")
        }
        if (microphone.state != AudioRecord.STATE_INITIALIZED) {
            microphone.release()
            return finish(problem = "no_microphone")
        }
        // Takes the AI's voice out of what the microphone hears.
        val filter = if (over) try { AcousticEchoCanceler.create(microphone.audioSessionId)?.apply { enabled = true } } catch (_: Exception) { null } else null
        if (over && filter?.enabled != true) {
            filter?.release()
            microphone.release()
            return finish()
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
                while (mine == turn && !enough) {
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
                    // A rest of the AI's voice gets past the filter, so cutting in takes a clear voice for a quarter of a second.
                    val voice = if (over && !speaking) level > maxOf(700.0, floor * 4) else level > maxOf(250.0, floor * 2.6)
                    if (!speaking) {
                        before.addLast(bytes.array())
                        if (before.size > (if (over) 35 else 20)) before.removeFirst()
                        loud = if (voice) loud + 1 else maxOf(0, loud - 1)
                        if (loud >= (if (over) 13 else 5)) {
                            speaking = true
                            if (over) activity.runOnUiThread { if (mine == turn) onCutIn() }
                            before.forEach(sound::write)
                        } else if (!over && frames > 400) {
                            break
                        }
                    } else {
                        sound.write(bytes.array())
                        quiet = if (voice) 0 else quiet + 1
                        if (quiet >= (if (talk) 25 else 45) || sound.size() > RATE * 2 * 90) break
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
                filter?.release()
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
}
