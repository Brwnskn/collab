package com.bsquared.collabrater

import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaDataSource
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.concurrent.thread

/** The few things the app needs from Android itself. */
class MainActivity : FlutterActivity() {
    private val saveCode = 7101
    private val openCode = 7103
    private var device: MethodChannel? = null
    private val ear = Ear(this) { device?.invokeMethod("cutIn", null) }
    private val packs = Packs(this)
    private var saveFrom: String? = null
    private var player: MediaPlayer? = null
    private var speaking: MethodChannel.Result? = null

    /** Ends what is playing. Whoever waits for a spoken answer hears whether it was said to the end. */
    private fun hush(done: Boolean = false) {
        val result = speaking
        speaking = null
        player?.release()
        player = null
        result?.success(done)
    }

    private var away: MethodChannel? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // From now on no copy without a screen starts. One that is at work is asked to stop, and the app waits for it in "mayOpen".
        here = this
        Away.release {}
        super.onCreate(savedInstanceState)
    }

    override fun onResume() {
        super.onResume()
        seen = true
        // Whoever opens the app sees the work in it. A notice that stayed would still show its words after somebody else has signed in.
        getSystemService(NotificationManager::class.java).cancelAll()
    }

    override fun onPause() {
        seen = false
        super.onPause()
    }

    /** Something scheduled is due while this app is in the background. */
    fun due(done: (Map<*, *>?) -> Unit) {
        val to = away ?: return done(null)
        to.invokeMethod("due", null, object : MethodChannel.Result {
            override fun success(result: Any?) = done(result as? Map<*, *>)
            override fun error(code: String, message: String?, details: Any?) = done(null)
            override fun notImplemented() = done(null)
        })
    }

    companion object {
        /** This app while it is open, also in the background. */
        var here: MainActivity? = null

        /** True while the user looks at it. */
        var seen = false
    }

    private var waiting: MethodChannel.Result? = null
    private var bytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        away = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Away.CHANNEL)
        away?.setMethodCallHandler { call, result ->
            // The app asks this before it reads the chats.
            if (call.method == "mayOpen") Away.release { result.success(null) } else result.notImplemented()
        }
        device = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "collabrater/device")
        device?.setMethodCallHandler { call, result ->
            when (call.method) {
                // Android's own window, where the user picks the place. The app needs no access to other files.
                "save" -> {
                    val name = call.argument<String>("name")!!
                    val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
                    bytes = call.argument<ByteArray>("bytes")
                    // Sound and video are too large to hand over at once, so they come as a file of the app's own.
                    saveFrom = call.argument<String>("path")
                    ask(result, saveCode, Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        setType(type ?: "application/octet-stream")
                        putExtra(Intent.EXTRA_TITLE, name)
                    })
                }
                // Android 10 and newer let an app put files of its own in Downloads, without access to any others.
                "saveInFolder" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        result.success(false)
                    } else {
                        val name = call.argument<String>("name")!!
                        val folder = call.argument<String>("folder")!!
                        val content = call.argument<ByteArray>("bytes")
                        val from = call.argument<String>("path")
                        val replace = call.argument<Boolean>("replace") ?: false
                        val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
                        work(result) {
                            val files = MediaStore.Downloads.EXTERNAL_CONTENT_URI
                            val old = mutableListOf<android.net.Uri>()
                            if (replace) {
                                // Leaves the phone some room of its own.
                                val room = android.os.StatFs(android.os.Environment.getExternalStorageDirectory().path).availableBytes
                                if (room < (content?.size ?: 0).toLong() + 100_000_000L) throw java.io.IOException("no room")
                                contentResolver.query(files, arrayOf(MediaStore.MediaColumns._ID),
                                    // "new" is one that was cut off before it got its name.
                                    "${MediaStore.MediaColumns.DISPLAY_NAME} IN (?, ?) AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                                    arrayOf(name, "new $name", "Download/CollabRater/$folder/"), null)?.use { found ->
                                    while (found.moveToNext()) old.add(android.content.ContentUris.withAppendedId(files, found.getLong(0)))
                                }
                            }
                            val about = ContentValues().apply {
                                put(MediaStore.MediaColumns.DISPLAY_NAME, if (replace) "new $name" else name)
                                put(MediaStore.MediaColumns.MIME_TYPE, type ?: "application/octet-stream")
                                put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/CollabRater/$folder")
                                put(MediaStore.MediaColumns.IS_PENDING, 1)
                            }
                            // Android itself adds a number when the name is taken.
                            val place = contentResolver.insert(files, about)!!
                            try {
                                contentResolver.openOutputStream(place)!!.use { to ->
                                    if (from != null) File(from).inputStream().use { it.copyTo(to) } else to.write(content!!)
                                }
                                contentResolver.update(place, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
                            } catch (problem: Exception) {
                                // Half a file is worse than none.
                                contentResolver.delete(place, null, null)
                                throw problem
                            }
                            if (replace) {
                                old.forEach { contentResolver.delete(it, null, null) }
                                contentResolver.update(place, ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, name) }, null, null)
                            }
                            true
                        }
                    }
                }
                // Voices that Google Play keeps for us. See Packs.kt.
                "pack" -> packs.state(call.argument<String>("name")!!, result)
                "dropPack" -> {
                    packs.drop(call.argument<String>("name")!!)
                    result.success(null)
                }
                // The app listens by itself. No window of Google's opens. See Ear.kt.
                "hear" -> ear.hear(result, call.argument<Boolean>("over") ?: false, call.argument<Boolean>("talk") ?: false)
                "finishListening" -> {
                    ear.enough()
                    result.success(null)
                }
                "stopListening" -> {
                    ear.stop()
                    result.success(null)
                }
                // Android's own window for choosing a sound or a video. The app gets a copy of that one file.
                "openMedia" -> ask(result, openCode, Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    setType(call.argument<String>("type"))
                })
                "decode" -> work(result) { decode(call.argument<String>("path")!!, call.argument<String>("out")!!) }
                "length" -> work(result) { MediaMetadataRetriever().use(call.argument<String>("path")!!) { it.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L } }
                "frame" -> work(result) {
                    MediaMetadataRetriever().use(call.argument<String>("path")!!) { r ->
                        val picture = r.getFrameAtTime(call.argument<Number>("ms")!!.toLong() * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                        picture?.let { ByteArrayOutputStream().apply { small(it).compress(Bitmap.CompressFormat.JPEG, 80, this) }.toByteArray() }
                    }
                }
                "cut" -> work(result) {
                    cut(call.argument<String>("path")!!, call.argument<String>("out")!!, call.argument<Number>("from")!!.toLong() * 1000,
                        call.argument<Number>("to")!!.toLong() * 1000, call.argument<Boolean>("sound") ?: true)
                    true
                }
                "play" -> try {
                    hush()
                    player = MediaPlayer().apply {
                        setDataSource(call.argument<String>("path"))
                        prepare()
                        start()
                    }
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
                // An answer in CollabRater's own voice. It says when the last word has been spoken.
                "speakSound" -> {
                    hush()
                    val sound = call.argument<ByteArray>("bytes")!!
                    speaking = result
                    try {
                        player = MediaPlayer().apply {
                            setDataSource(object : MediaDataSource() {
                                override fun getSize() = sound.size.toLong()
                                override fun readAt(at: Long, to: ByteArray, offset: Int, size: Int): Int {
                                    if (at >= sound.size) return -1
                                    val n = minOf(size, sound.size - at.toInt())
                                    System.arraycopy(sound, at.toInt(), to, offset, n)
                                    return n
                                }
                                override fun close() {}
                            })
                            setOnPreparedListener { it.playbackParams = it.playbackParams.setSpeed(call.argument<Double>("speed")!!.toFloat()) }
                            setOnCompletionListener { hush(true) }
                            setOnErrorListener { _, _, _ -> hush(); true }
                            prepareAsync()
                        }
                    } catch (_: Exception) {
                        hush()
                    }
                }
                "stopPlaying" -> {
                    hush()
                    result.success(null)
                }
                // A phone that falls asleep would drop the video call.
                "awake" -> {
                    val screen = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.argument<Boolean>("on") == true) window.addFlags(screen) else window.clearFlags(screen)
                    result.success(null)
                }
                // How much memory is in the device, and whether it is a Chromebook. It decides how many AIs fit at the table.
                "memory" -> {
                    val about = android.app.ActivityManager.MemoryInfo()
                    (getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager).getMemoryInfo(about)
                    val chromebook = packageManager.hasSystemFeature("org.chromium.arc") || packageManager.hasSystemFeature("org.chromium.arc.device_management")
                    result.success(mapOf("bytes" to about.totalMem, "chromebook" to chromebook))
                }
                // When the next scheduled item is due, or nothing when there is none.
                "wakeAt" -> {
                    Away.plan(applicationContext, call.argument<Number>("at")?.toLong())
                    result.success(null)
                }
                "askNotices" -> {
                    if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7105)
                    result.success(null)
                }
                "id" -> result.success(Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID))
                "sound" -> {
                    try {
                        RingtoneManager.getRingtone(applicationContext, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))?.play()
                    } catch (_: Exception) {
                        // A phone without a sound set stays quiet.
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Runs slow work away from the screen, and brings the answer back to it. */
    private fun work(result: MethodChannel.Result, job: () -> Any?) {
        thread {
            try {
                val value = job()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("failed", e.message, null) }
            }
        }
    }

    private fun <T> MediaMetadataRetriever.use(path: String, job: (MediaMetadataRetriever) -> T): T {
        try {
            setDataSource(path)
            return job(this)
        } finally {
            release()
        }
    }

    private fun small(picture: Bitmap): Bitmap {
        val k = 640f / maxOf(picture.width, picture.height)
        return if (k >= 1f) picture else Bitmap.createScaledBitmap(picture, (picture.width * k).toInt(), (picture.height * k).toInt(), true)
    }

    private fun track(source: MediaExtractor, kind: String): Int =
        (0 until source.trackCount).firstOrNull { source.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(kind) == true } ?: -1

    /** Turns any sound the phone knows into plain 16-bit samples in a file. Returns the rate and the number of channels. */
    private fun decode(path: String, out: String): Map<String, Int> {
        val source = MediaExtractor()
        source.setDataSource(path)
        val at = track(source, "audio/")
        require(at >= 0) { "no sound" }
        source.selectTrack(at)
        val format = source.getTrackFormat(at)
        var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        // How much silence the maker of the file put in front, usually about 2,000 samples. Android 9 misreads it in some videos
        // and would throw away the whole first second, so a number that can't be right is not believed.
        if (format.containsKey("encoder-delay") && format.getInteger("encoder-delay") > 5000) format.setInteger("encoder-delay", 0)
        val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(format, null, null, 0)
        codec.start()
        val info = MediaCodec.BufferInfo()
        var fed = false
        try {
            File(out).outputStream().buffered().use { file ->
                while (true) {
                    if (!fed) {
                        val i = codec.dequeueInputBuffer(10000)
                        if (i >= 0) {
                            val size = source.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                fed = true
                            } else {
                                codec.queueInputBuffer(i, 0, size, source.sampleTime, 0)
                                source.advance()
                            }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 10000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        rate = codec.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = codec.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    } else if (o >= 0) {
                        val part = ByteArray(info.size)
                        codec.getOutputBuffer(o)!!.apply { position(info.offset) }.get(part)
                        file.write(part)
                        codec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
            }
        } finally {
            codec.release()
            source.release()
        }
        return mapOf("rate" to rate, "channels" to channels)
    }

    /** Copies one part of a video into a new file. The pictures are not made again, so nothing gets worse. */
    private fun cut(path: String, out: String, from: Long, to: Long, sound: Boolean) {
        val turn = MediaMetadataRetriever().use(path) { it.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0 }
        val muxer = MediaMuxer(out, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        muxer.setOrientationHint(turn)
        val sources = (if (sound) listOf("video/", "audio/") else listOf("video/")).mapNotNull { kind ->
            val source = MediaExtractor()
            source.setDataSource(path)
            val at = track(source, kind)
            if (at < 0) {
                source.release()
                null
            } else {
                source.selectTrack(at)
                source to muxer.addTrack(source.getTrackFormat(at))
            }
        }
        require(sources.isNotEmpty()) { "no video" }
        muxer.start()
        val room = ByteBuffer.allocate(8 * 1024 * 1024)
        val info = MediaCodec.BufferInfo()
        // A video can only start on a whole picture, so the cut begins at the nearest one before the chosen time.
        // Older phones can land much earlier, so look on from there for the last whole picture.
        val first = sources.first().first
        first.seekTo(from, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        var start = maxOf(0L, first.sampleTime)
        while (first.sampleTime in 0..from) {
            if (first.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) start = first.sampleTime
            if (!first.advance()) break
        }
        for ((source, place) in sources) {
            source.seekTo(start, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            while (true) {
                val size = source.readSampleData(room, 0)
                val time = source.sampleTime
                if (size < 0 || time > to) break
                if (time >= start) {
                    val whole = source.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                    info.set(0, size, time - start, if (whole) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                    muxer.writeSampleData(place, room, info)
                }
                source.advance()
            }
            source.release()
        }
        muxer.stop()
        muxer.release()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == Ear.PERMISSION) ear.answered(grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
    }

    override fun onDestroy() {
        if (here === this) here = null
        ear.stop()
        hush()
        super.onDestroy()
    }

    private fun ask(result: MethodChannel.Result, code: Int, intent: Intent) {
        waiting?.success(null)
        waiting = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, code)
        } catch (_: ActivityNotFoundException) {
            finish("none")
        }
    }

    private fun finish(problem: String? = null, value: Any? = null) {
        val result = waiting
        waiting = null
        if (problem == null) result?.success(value) else result?.error(problem, null, null)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            saveCode -> {
                val place = data?.data
                val content = bytes
                val from = saveFrom
                bytes = null
                saveFrom = null
                if (resultCode != Activity.RESULT_OK || place == null || (content == null && from == null)) return finish(value = false)
                val result = waiting ?: return
                waiting = null
                work(result) {
                    contentResolver.openOutputStream(place, "wt")!!.use { to ->
                        if (from != null) File(from).inputStream().use { it.copyTo(to) } else to.write(content!!)
                    }
                    true
                }
            }
            openCode -> {
                val place = data?.data
                if (resultCode != Activity.RESULT_OK || place == null) return finish(value = null)
                val result = waiting ?: return
                waiting = null
                work(result) {
                    val name = contentResolver.query(place, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "file"
                    val copy = File.createTempFile("media", ".part", cacheDir)
                    contentResolver.openInputStream(place)!!.use { from -> copy.outputStream().use { from.copyTo(it) } }
                    mapOf("path" to copy.path, "name" to name)
                }
            }
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }
}
