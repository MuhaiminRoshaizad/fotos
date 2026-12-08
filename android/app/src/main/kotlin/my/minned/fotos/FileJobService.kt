package my.minned.fotos

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock

/**
 * Runs a move, copy or extraction ([FileWork]) as a foreground service, so
 * it carries on when fotos is left or swiped away and the screen turns off,
 * as [SaveService] does for a video save. Its notification counts the
 * tasks, with Stop...; when fotos is not on show at the end, a second one
 * says how it went.
 */
class FileJobService : Service() {
    companion object {
        private const val CHANNEL = "files"
        private const val ONGOING = 43
        private const val OUTCOME = 44

        /** Opens fotos to ask whether to stop, as the save's Stop... does. */
        const val ACTION_ASK_STOP = "my.minned.fotos.ASK_STOP_FILES"

        /**
         * Starts a job of [kind] ("move", "copy" or "extract") over [tasks].
         * [labels] are the words for it: verb ("Moving"), done ("Moved"),
         * fail ("move"), what ("402 folders") and place ("to Haikyuu").
         * Must be called while fotos is on screen, the only time Android
         * lets an app start a foreground service.
         */
        fun start(context: Context, kind: String, tasks: List<FileWork.Task>, labels: Map<String, String>) {
            FileJobService.pending = Pending(kind, tasks, labels)
            context.startForegroundService(Intent(context, FileJobService::class.java))
        }

        /** Too much for an Intent's extras (thousands of paths), so handed over in memory. */
        private class Pending(val kind: String, val tasks: List<FileWork.Task>, val labels: Map<String, String>)

        @Volatile private var pending: Pending? = null

        /** Asked to start, and not yet running ([FileJob.running]). */
        val starting: Boolean get() = pending != null
    }

    private val main = Handler(Looper.getMainLooper())
    private var work: FileWork? = null
    private var wake: PowerManager.WakeLock? = null
    private var labels: Map<String, String> = emptyMap()
    private var total = 0
    private var shownDone = -1
    private var shownAt = 0L

    private val notifications get() = getSystemService(NotificationManager::class.java)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val job = pending
        pending = null
        // One job at a time; fotos refuses a second before it gets here.
        if (job == null || work != null) {
            if (work == null) stopSelf()
            return START_NOT_STICKY
        }
        labels = job.labels
        total = job.tasks.size
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL, "Moving and extracting files", NotificationManager.IMPORTANCE_LOW),
        )
        startForeground(ONGOING, progress(0, 0.0, ""), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        wake = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "fotos:files")
            .apply { acquire(6 * 60 * 60 * 1000L) }
        val w = FileWork(applicationContext, job.kind, job.tasks) { done, part, name ->
            FileJob.progress(done, part, name)
            main.post { show(done, part, name) }
        }
        work = w
        val id = System.currentTimeMillis()
        FileJob.started(id, job.kind, total, labels) { w.cancelled = true }
        Thread {
            val results = try {
                w.run()
            } catch (e: Exception) {
                emptyList()
            }
            main.post { finish(id, job.kind, results, w.cancelled) }
        }.start()
        return START_NOT_STICKY
    }

    /** dataSync's six hours a day are used up: stop, as Android requires within seconds. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        work?.cancelled = true
    }

    override fun onDestroy() {
        wake?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    /** The notification follows each new task, and otherwise once a second. */
    private fun show(done: Int, part: Double, name: String) {
        val now = SystemClock.uptimeMillis()
        if (done == shownDone && now - shownAt < 1000) return
        shownDone = done
        shownAt = now
        notifications.notify(ONGOING, progress(done, part, name))
    }

    private fun finish(id: Long, kind: String, results: List<Map<String, Any?>>, cancelled: Boolean) {
        work = null
        wake?.takeIf { it.isHeld }?.release()
        val outcome = mapOf(
            "id" to id,
            "kind" to kind,
            "labels" to labels,
            "total" to total,
            "cancelled" to cancelled,
            "results" to results,
        )
        FileJob.finished(applicationContext, outcome)
        stopForeground(STOP_FOREGROUND_REMOVE)
        // On screen, fotos says how it went itself.
        if (!FileJob.visible) told(results, cancelled)?.let { notifications.notify(OUTCOME, it) }
        stopSelf()
    }

    private fun progress(done: Int, part: Double, name: String): Notification {
        val finishing = done >= total
        val verb = labels["verb"] ?: ""
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notify)
            .setContentTitle(
                when {
                    finishing -> "Finishing"
                    total > 1 -> "$verb ${done + 1} of $total"
                    else -> verb
                },
            )
            .setContentText(name.ifEmpty { labels["what"] ?: "" })
            // Counted in thousandths so one big folder still moves the bar.
            .setProgress(1000, ((done + part) * 1000 / total).toInt().coerceIn(0, 1000), finishing)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentIntent(openApp())
            .apply {
                if (!finishing) {
                    addAction(
                        Notification.Action.Builder(
                            null,
                            "Stop…",
                            PendingIntent.getActivity(
                                this@FileJobService,
                                3,
                                Intent(ACTION_ASK_STOP)
                                    .setClass(this@FileJobService, MainActivity::class.java)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                            ),
                        ).build(),
                    )
                }
            }
            .build()
    }

    /** How the job ended, or null when it was stopped, which the user did. */
    private fun told(results: List<Map<String, Any?>>, cancelled: Boolean): Notification? {
        if (cancelled) return null
        val failed = results.count { it["ok"] != true } + (total - results.size)
        val what = labels["what"] ?: ""
        val b = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notify)
            .setAutoCancel(true)
            .setContentIntent(openApp())
        return if (failed == 0) {
            b.setContentTitle("${labels["done"]} $what")
                .setContentText(labels["place"] ?: "")
                .build()
        } else {
            val verb = labels["fail"]
            b.setContentTitle(if (total == 1) "Couldn't $verb $what" else "Couldn't $verb $failed of $what")
                .setContentText("Open fotos to see what's left.")
                .build()
        }
    }

    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        this,
        0,
        packageManager.getLaunchIntentForPackage(packageName),
        PendingIntent.FLAG_IMMUTABLE,
    )
}
