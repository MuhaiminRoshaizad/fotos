package my.minned.fotos

import android.app.NotificationManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/**
 * The one move, copy or extraction that can run at a time, kept for the
 * whole process so it outlives the screen that started it, as [SaveJob]
 * does for a video save. Flutter follows it through [listener] while it is
 * attached. Its outcome is also written to a file until Flutter has dealt
 * with it ([take]): a move still has pins and galleries to follow after it
 * once fotos comes back, even if Android ended the process meanwhile.
 * Touched on the main thread only, except [progress].
 */
object FileJob {
    private val main = Handler(Looper.getMainLooper())

    /** Sends an event to Dart (method, argument); set while Flutter is attached. */
    var listener: ((String, Any?) -> Unit)? = null

    /** Whether a fotos screen is on show; set by MainActivity. */
    var visible = false

    var running = false
        private set
    private var id = 0L
    private var kind = ""
    private var labels: Map<String, String> = emptyMap()
    private var done = 0
    private var total = 0
    private var part = 0.0
    private var name = ""
    private var cancel: (() -> Unit)? = null

    // The worker's own record of what it last sent, apart from the fields
    // above, which the main thread writes.
    private var lastReport = 0L
    private var lastDone = -1
    private var lastName = ""

    private fun store(context: Context) = File(context.filesDir, "file_job_outcome.json")

    /**
     * What is running, with [labels] (the words fotos shows for it) and how
     * far it has got; and the outcome of an earlier job Flutter has not yet
     * taken, if any.
     */
    fun status(context: Context): Map<String, Any?> = mapOf(
        "running" to running,
        "id" to id,
        "kind" to kind,
        "labels" to labels,
        "done" to done,
        "total" to total,
        "part" to part,
        "name" to name,
        "outcome" to store(context).takeIf { it.exists() }?.let { plain(JSONObject(it.readText())) },
    )

    fun started(id: Long, kind: String, total: Int, labels: Map<String, String>, cancel: () -> Unit) {
        running = true
        this.id = id
        this.kind = kind
        this.total = total
        this.labels = labels
        this.cancel = cancel
        done = 0
        part = 0.0
        name = ""
        lastReport = 0L
        lastDone = -1
        lastName = ""
    }

    /**
     * From the worker: task [done] of the total is [part] through, on file
     * [name]. Flutter hears at most ten a second, and every new task.
     */
    fun progress(done: Int, part: Double, name: String) {
        val now = SystemClock.uptimeMillis()
        val newTask = done != lastDone || name != lastName
        if (!newTask && now - lastReport < 100) return
        lastReport = now
        lastDone = done
        lastName = name
        main.post {
            this.done = done
            this.part = part
            this.name = name
            listener?.invoke("fileJobProgress", mapOf("done" to done, "part" to part, "name" to name))
        }
    }

    /** Ends the job with [outcome], kept until Flutter [take]s it. */
    fun finished(context: Context, outcome: Map<String, Any?>) {
        running = false
        cancel = null
        store(context).writeText(JSONObject(outcome).toString())
        listener?.invoke("fileJobDone", outcome)
    }

    /** Flutter has dealt with the outcome of job [id]. */
    fun take(context: Context, id: Long) {
        val f = store(context)
        if (!f.exists()) return
        if (JSONObject(f.readText()).optLong("id") != id) return
        f.delete()
        // On screen, fotos has just shown how it went, so the notification
        // repeats it. In the background the notification is all there is,
        // so it stays.
        if (visible) {
            context.getSystemService(NotificationManager::class.java)
                .cancel(FileJobService.OUTCOME)
        }
    }

    fun cancel() {
        cancel?.invoke()
    }

    /** A stored outcome back as maps and lists the channel can carry. */
    private fun plain(v: Any?): Any? = when (v) {
        JSONObject.NULL -> null
        is JSONObject -> v.keys().asSequence().associateWith { plain(v.get(it)) }
        is JSONArray -> (0 until v.length()).map { plain(v.get(it)) }
        else -> v
    }
}
