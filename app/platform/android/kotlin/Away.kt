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
    private var channel: MethodChannel? = null

    /** What Android wants now, and what the running copy was started for. They differ while an old copy is still writing. */
    private var job: JobParameters? = null
    private var doing: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        job = params
        // A copy from before may still be writing. Two of them may never have the same chats open.
        release { begin(params) }
        return true
    }

    private fun begin(params: JobParameters) {
        // Android may have ended it while it waited.
        if (job !== params) return
        running = this
        doing = params
        // The app is open somewhere in the background. Two copies may never write the same chats, so that one does the work.
        val app = MainActivity.here
        if (app != null) {
            app.due { if (doing === params) finish(it) }
            return
        }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val made = FlutterEngine(applicationContext)
        engine = made
        val to = MethodChannel(made.dartExecutor.binaryMessenger, CHANNEL)
        channel = to
        to.setMethodCallHandler { call, result ->
            if (call.method == "done") {
                result.success(null)
                val said = call.arguments as? Map<*, *>
                // Not from inside the call itself, because this ends the engine that made it.
                main.post { if (engine === made) finish(said) }
            } else {
                result.notImplemented()
            }
        }
        made.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "whileAway"))
    }

    /** Android ends it, for example after ten minutes or when the internet is gone. It starts again later. The copy may still write what it has. */
    override fun onStopJob(params: JobParameters): Boolean {
        job = null
        doing = null
        if (engine == null) {
            if (running === this) running = null
        } else {
            release {}
        }
        return true
    }

    private fun close() {
        engine?.destroy()
        engine = null
        channel = null
        doing = null
        stopping = false
        if (running === this) running = null
    }

    /** How the work ended. Only SAVED is a success, and only Dart can say so, after the last save was written. */
    private enum class End { SAVED, UNSAVED, STOPPED, FAILED, FORCED }

    private fun endOf(said: Map<*, *>?) = when (said?.get("state")) {
        "saved" -> End.SAVED
        "unsaved" -> End.UNSAVED
        "stopped" -> End.STOPPED
        else -> End.FAILED
    }

    /** The work is over, one way or another. */
    private fun finish(said: Map<*, *>?, end: End = endOf(said)) {
        val params = doing
        close()
        if (params != null) {
            if (job === params) job = null
            jobFinished(params, false)
            report(said, end)
        }
        // Whoever waited for this copy to be gone goes on now.
        val then = waiting.toList()
        waiting.clear()
        then.forEach { it() }
    }

    private fun report(said: Map<*, *>?, end: End) {
        // For UNSAVED the title says that it was not done. STOPPED, FAILED and FORCED say nothing, because it is done again.
        val title = if (end == End.SAVED || end == End.UNSAVED) said?.get("title") as? String else null
        if (title != null && !MainActivity.seen) tell(title, said?.get("text") as? String ?: "", said?.get("group") as? String ?: title)
        // What was not saved or not finished is tried again in half an hour. What can't be done now, for example because the keys are locked, too.
        val later = System.currentTimeMillis() + 30 * 60 * 1000
        val next = (said?.get("next") as? Number)?.toLong()
        plan(applicationContext, if (end != End.SAVED || (next != null && next <= System.currentTimeMillis())) later else next)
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

        private var stopping = false
        private val waiting = mutableListOf<() -> Unit>()

        /** How long a copy gets to write what it has. One that hangs longer is ended, so the app can always be opened. */
        private const val LONGEST = 10_000L

        /**
         * Goes on as soon as no copy without a screen is left. A running one is asked to stop. It says "done" when everything is written.
         * What it had not finished is done again.
         */
        fun release(then: () -> Unit) {
            val away = running
            val engine = away?.engine
            if (away == null || engine == null) return then()
            waiting.add(then)
            if (stopping) return
            stopping = true
            away.channel?.invokeMethod("stop", null)
            away.main.postDelayed({ if (away.engine === engine) away.finish(null, End.FORCED) }, LONGEST)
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
