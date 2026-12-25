package com.bsquared.collabrater

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.media.RingtoneManager
import android.provider.Settings
import android.speech.RecognizerIntent
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The few things the app needs from Android itself. */
class MainActivity : FlutterActivity() {
    private val saveCode = 7101
    private val listenCode = 7102
    private var waiting: MethodChannel.Result? = null
    private var bytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "collabrater/device").setMethodCallHandler { call, result ->
            when (call.method) {
                // Android's own window, where the user picks the place. The app needs no access to other files.
                "save" -> {
                    val name = call.argument<String>("name")!!
                    val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
                    bytes = call.argument<ByteArray>("bytes")
                    ask(result, saveCode, Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        setType(type ?: "application/octet-stream")
                        putExtra(Intent.EXTRA_TITLE, name)
                    })
                }
                // Android's own voice window. The app never hears or records the voice, it only gets the words.
                "listen" -> ask(result, listenCode, Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("language"))
                })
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
                bytes = null
                if (resultCode != Activity.RESULT_OK || place == null || content == null) return finish(value = false)
                try {
                    contentResolver.openOutputStream(place, "wt")!!.use { it.write(content) }
                    finish(value = true)
                } catch (_: Exception) {
                    finish("failed")
                }
            }
            listenCode -> finish(value = data?.takeIf { resultCode == Activity.RESULT_OK }
                ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull())
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }
}
