package com.bsquared.collabrater

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Scheduled items, while nobody is there. Android starts this at about the set time, as soon as there is internet, also after the phone
 * was switched off and on. It opens no screen. The work itself is whileAway() in lib/main.dart.
 */
class Away : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var job: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        job = params
        running = this
        // The app is open somewhere in the background. Two copies may never write the same chats, so that one does the work.
        val app = MainActivity.here
        if (app != null) {
            app.due { finish(it) }
            return true
        }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val made = FlutterEngine(applicationContext)
        engine = made
        MethodChannel(made.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "done") {
                result.success(null)
                val said = call.arguments as? Map<*, *>
                // Not from inside the call itself, because this ends the engine that made it.
                main.post { finish(said) }
            } else {
                result.notImplemented()
            }
        }
        made.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "whileAway"))
        return true
    }

    /** Android ends it, for example after ten minutes or when the internet is gone. It starts again later. */
    override fun onStopJob(params: JobParameters): Boolean {
        close()
        return true
    }

    private fun close() {
        engine?.destroy()
        engine = null
        job = null
        if (running === this) running = null
    }

    private fun finish(said: Map<*, *>?) {
        val params = job ?: return
        close()
        jobFinished(params, false)
        val title = said?.get("title") as? String
        if (title != null && !MainActivity.seen) tell(title, said["text"] as? String ?: "", said["group"] as? String ?: title)
        // What could not be done now, for example because the keys are locked, is not tried over and over.
        val later = System.currentTimeMillis() + 30 * 60 * 1000
        val next = (said?.get("next") as? Number)?.toLong()
        plan(applicationContext, if (said == null) later else if (next != null && next <= System.currentTimeMillis()) later else next)
    }

    /** A notice that the work is done. Without the user's permission Android shows none. */
    private fun tell(title: String, text: String, group: String) {
        val notices = getSystemService(NotificationManager::class.java)
        notices.createNotificationChannel(NotificationChannel(CHANNEL, group, NotificationManager.IMPORTANCE_DEFAULT))
        val start = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        notices.notify(
            title.hashCode(),
            Notification.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_popup_reminder)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(PendingIntent.getActivity(this, 0, start, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
                .setAutoCancel(true)
                .build(),
        )
    }

    companion object {
        const val CHANNEL = "collabrater/away"
        private const val ID = 7107
        private var running: Away? = null

        /** The user opens the app, so the copy without a screen stops at once. What it had not finished is done again. */
        fun stop() {
            val away = running ?: return
            if (away.engine == null) return
            val params = away.job
            away.close()
            if (params != null) away.jobFinished(params, false)
        }

        /** Asks Android to wake the app. Null when nothing is planned. */
        fun plan(context: Context, at: Long?) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            if (at == null) return jobs.cancel(ID)
            jobs.schedule(
                JobInfo.Builder(ID, ComponentName(context, Away::class.java))
                    .setMinimumLatency(maxOf(0L, at - System.currentTimeMillis()))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build(),
            )
        }
    }
}
