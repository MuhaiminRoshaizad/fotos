package my.minned.fotos

import android.content.Context
import java.io.File
import java.nio.file.Files
import java.util.concurrent.CancellationException

/**
 * The work behind a file job, run off the main thread: moves, copies or ZIP
 * extractions, one task after another. MediaStore hears about the files in
 * batches; one scan per task made a move of hundreds of folders crawl.
 */
class FileWork(
    private val context: Context,
    private val kind: String,
    private val tasks: List<Task>,
    private val report: (done: Int, part: Double, name: String) -> Unit,
) {
    /**
     * A move or copy of [from] to [to], or the ZIP [from] extracted into [to]
     * with [strip] taken off the front of each entry name. [to] is a name
     * fotos chose as free, and is never written over.
     */
    class Task(val from: String, val to: String, val strip: String)

    companion object {
        private const val SCAN_BATCH = 500

        /** Kinds MediaStore lists, the only files a move or copy re-scans. */
        private fun isMedia(path: String): Boolean {
            val mime = FilesNative.mimeOf(path)
            return mime.startsWith("image/") || mime.startsWith("video/")
        }

        private fun mediaUnder(f: File): List<String> = f.walkTopDown()
            .filter { it.isFile && isMedia(it.path) }
            .map { it.path }
            .toList()
    }

    /** Set from any thread; the task in hand stops at its next file. */
    @Volatile var cancelled = false

    private val unscanned = mutableListOf<String>()

    /**
     * One result per task started, in order: its from and to, whether it
     * worked, how many files it wrote or moved, and why not. A task stopped
     * part way is undone; the tasks after it never start.
     */
    fun run(): List<Map<String, Any?>> {
        val results = mutableListOf<Map<String, Any?>>()
        for ((i, t) in tasks.withIndex()) {
            if (cancelled) break
            val name = File(t.from).name
            report(i, 0.0, name)
            val outcome: Map<String, Any?> = try {
                if (File(t.to).exists()) throw IllegalStateException("exists")
                val count = when (kind) {
                    "move" -> move(t)
                    "copy" -> copy(t) { report(i, it, name) }
                    else -> extract(t) { report(i, it, name) }
                }
                mapOf("ok" to true, "count" to count)
            } catch (e: CancellationException) {
                // Remove the half-extracted comic or half-copied folder.
                File(t.to).deleteRecursively()
                mapOf("ok" to false, "error" to "cancelled")
            } catch (e: Exception) {
                val noSpace = e.message?.startsWith("not_enough_space:") == true
                mapOf("ok" to false, "error" to if (noSpace) "no_space" else "failed", "message" to e.message)
            }
            results.add(mapOf("from" to t.from, "to" to t.to) + outcome)
        }
        report(tasks.size, 0.0, "")
        flush()
        return results
    }

    /** A rename on the same volume: nothing is copied, so it can't be stopped half done. */
    private fun move(t: Task): Int {
        val from = File(t.from)
        val before = mediaUnder(from)
        Files.move(from.toPath(), File(t.to).toPath())
        // The old paths leave MediaStore and the new ones join it.
        scanLater(before)
        scanLater(before.map { t.to + it.substring(t.from.length) })
        return before.size
    }

    private fun copy(t: Task, part: (Double) -> Unit): Int {
        val from = File(t.from)
        val to = File(t.to)
        if (!from.isDirectory) {
            if (cancelled) throw CancellationException()
            Files.copy(from.toPath(), to.toPath())
            if (isMedia(to.path)) scanLater(listOf(to.path))
            return 1
        }
        val files = mutableListOf<File>()
        from.walkTopDown().forEach {
            // Empty folders come along too.
            if (it.isDirectory) File(to, it.relativeTo(from).path).mkdirs() else files.add(it)
        }
        files.forEachIndexed { i, f ->
            if (cancelled) throw CancellationException()
            val dest = File(to, f.relativeTo(from).path)
            Files.copy(f.toPath(), dest.toPath())
            if (isMedia(dest.path)) scanLater(listOf(dest.path))
            part((i + 1).toDouble() / files.size)
        }
        return files.size
    }

    private fun extract(t: Task, part: (Double) -> Unit): Int {
        val written = FilesNative.extract(t.from, t.to, t.strip) { done, total ->
            if (cancelled) throw CancellationException()
            part(done.toDouble() / total)
        }
        scanLater(written)
        return written.size
    }

    private fun scanLater(paths: List<String>) {
        unscanned.addAll(paths)
        if (unscanned.size >= SCAN_BATCH) flush()
    }

    private fun flush() {
        if (unscanned.isEmpty()) return
        FilesNative.scan(context, unscanned.toList())
        unscanned.clear()
    }
}
