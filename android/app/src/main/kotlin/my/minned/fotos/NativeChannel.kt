package my.minned.fotos

import android.app.Activity
import android.graphics.Rect
import android.media.ExifInterface
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import my.minned.fotos.widget.FotosWidgetProvider
import my.minned.fotos.widget.WidgetConfig

/** Android work Flutter has no API for. Slow calls run off the main thread. */
class NativeChannel(
    private val activity: Activity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val NAME = "my.minned.fotos/native"
    }

    private val io = Executors.newCachedThreadPool()

    // Thumbnails for Files tiles. A fling or the scroll handle can ask for
    // dozens at once; three at a time keeps the rest of the app responsive.
    private val thumbs = Executors.newFixedThreadPool(3)

    // Frames for the video strips: one reader at a time per task.
    private val frames = Executors.newFixedThreadPool(VideoFrameReader.READERS)
    private val frameReaders = java.util.concurrent.ConcurrentHashMap<Int, VideoFrameReader>()
    private val nextFrameReader = java.util.concurrent.atomic.AtomicInteger()

    @Volatile private var takeout: TakeoutImporter? = null

    // Hears the video save, which outlives this screen, while it is open.
    private val saveEvents: (String, Any?) -> Unit = { method, arg -> channel.invokeMethod(method, arg) }

    // And the move, copy or extraction, likewise.
    private val fileEvents: (String, Any?) -> Unit = { method, arg -> channel.invokeMethod(method, arg) }

    init {
        SaveJob.listener = saveEvents
        FileJob.listener = fileEvents
    }

    // The screen stays on while a Takeout import runs or a video plays. Two
    // reasons share one window flag, so pausing a video can't let the
    // screen sleep in the middle of an import.
    private var awakeForImport = false
    private var awakeForVideo = false

    private fun keepAwake() {
        val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (awakeForImport || awakeForVideo) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
    }

    /** Called as the screen goes: the save must not call into a Flutter that has gone. */
    fun detach() {
        if (SaveJob.listener === saveEvents) SaveJob.listener = null
        if (FileJob.listener === fileEvents) FileJob.listener = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "exif" -> background(result) { exif(call.argument<String>("path")!!) }
            "isMotionPhoto" -> background(result) {
                MotionPhotos.locate(call.argument<String>("path")!!) != null
            }
            "motionVideo" -> background(result) {
                MotionPhotos.extract(activity, call.argument<String>("path")!!)
            }
            "mediaSizes" -> background(result) { MediaSizes.all(activity) }
            "trashList" -> background(result) { TrashStore.list(activity) }
            "trashThumbnail" -> background(result) {
                TrashStore.thumbnail(
                    activity,
                    call.argument<String>("id")!!.toLong(),
                    call.argument<Boolean>("video")!!,
                    call.argument<Int>("px")!!,
                )
            }
            "favourite" -> MediaRequests.favourite(
                activity,
                call.argument<List<String>>("ids")!!,
                call.argument<List<Boolean>>("videos")!!,
                call.argument<Boolean>("value")!!,
            ) { ok -> result.success(ok) }
            "setTrashed" -> setTrashed(
                call.argument<List<String>>("ids")!!,
                call.argument<List<Boolean>>("videos")!!,
                call.argument<Boolean>("value")!!,
                result,
            )
            "deleteForever" -> MediaRequests.delete(
                activity,
                call.argument<List<String>>("ids")!!,
                call.argument<List<Boolean>>("videos")!!,
            ) { ok -> result.success(ok) }
            "awaitSplash" -> {
                val main = activity as? MainActivity
                // Answers whether to skip the flower: true when fotos was
                // opened to show one photo.
                if (main == null) result.success(false) else main.whenSplashGone { result.success(main.openedToView) }
            }
            "launchAsksStop" -> {
                // Handed out once, as launchUri is, so a later resume doesn't
                // ask again.
                val asks = MainActivity.asksToStopSave(activity.intent)
                if (asks) activity.intent = android.content.Intent(activity.intent).setAction(null)
                result.success(asks)
            }
            "launchAsksStopFiles" -> {
                val asks = MainActivity.asksToStopFiles(activity.intent)
                if (asks) activity.intent = android.content.Intent(activity.intent).setAction(null)
                result.success(asks)
            }
            "launchUri" -> {
                // Handed out once, so a later resume doesn't reopen it. Only
                // a View request is cleared: clearing any other wiped the save
                // notification's Stop... before launchAsksStop could read it
                // (found on the phone, 17/11/2026).
                val uri = MainActivity.viewUri(activity.intent)
                if (uri != null) activity.intent = android.content.Intent(activity.intent).setAction(null)
                result.success(uri)
            }
            "root" -> result.success(FilesNative.root())
            "rekeyWidgetAlbum" -> {
                val changed = WidgetConfig.rekeyAlbum(
                    activity, call.argument<String>("from")!!, call.argument<String>("to")!!,
                )
                // The widget reads its pictures again with the new id.
                FotosWidgetProvider.refresh(activity, changed.toIntArray())
                result.success(changed.size)
            }
            "hasAllFilesAccess" -> result.success(FilesNative.hasAllFilesAccess())
            "openAllFilesAccessSettings" -> {
                FilesNative.openAllFilesAccessSettings(activity)
                result.success(null)
            }
            "storage" -> result.success(FilesNative.storage())
            "scan" -> background(result) {
                FilesNative.scan(activity, call.argument<List<String>>("paths")!!)
            }
            "openWith" -> {
                try {
                    FilesNative.openWith(activity, call.argument<String>("path")!!)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "zipInfo" -> background(result) { FilesNative.zipInfo(call.argument<String>("path")!!) }
            "extract" -> background(result) {
                val written = FilesNative.extract(
                    call.argument<String>("zip")!!,
                    call.argument<String>("target")!!,
                    call.argument<String>("strip") ?: "",
                ) { done, total ->
                    activity.runOnUiThread {
                        channel.invokeMethod(
                            "extractProgress",
                            mapOf("done" to done, "total" to total),
                        )
                    }
                }
                FilesNative.scan(activity, written)
                written.size
            }
            // Starts a move, copy or extraction in FileJobService; its
            // progress and end come as fileJobProgress and fileJobDone
            // events (FileJob).
            "fileJobStart" -> {
                if (FileJob.running || FileJobService.starting) {
                    result.error("busy", "A file job is already running", null)
                    return
                }
                val tasks = call.argument<List<Map<String, String>>>("tasks")!!.map {
                    FileWork.Task(it["from"]!!, it["to"]!!, it["strip"] ?: "")
                }
                FileJobService.start(
                    activity,
                    call.argument<String>("kind")!!,
                    tasks,
                    call.argument<Map<String, String>>("labels")!!,
                )
                result.success(null)
            }
            "fileJobCancel" -> {
                FileJob.cancel()
                result.success(null)
            }
            "fileJobStatus" -> result.success(FileJob.status(activity))
            "fileJobTake" -> {
                FileJob.take(activity, call.argument<Number>("id")!!.toLong())
                result.success(null)
            }
            "pdfPageCount" -> background(result) {
                FilesNative.pdfPageCount(call.argument<String>("path")!!)
            }
            "zipCover" -> background(result) {
                FilesNative.zipCover(call.argument<String>("path")!!, call.argument<Int>("px")!!)
            }
            "zipPageCount" -> background(result, thumbs) {
                FilesNative.zipPageCount(call.argument<String>("path")!!)
            }
            "zipEntries" -> background(result) {
                FilesNative.zipEntries(call.argument<String>("path")!!)
            }
            "zipPageThumb" -> background(result) {
                FilesNative.zipPageThumb(
                    call.argument<String>("path")!!,
                    call.argument<String>("name")!!,
                    call.argument<Int>("px")!!,
                )
            }
            "zipRemove" -> background(result) {
                val path = call.argument<String>("path")!!
                val remaining = FilesNative.zipRemove(
                    path,
                    call.argument<List<String>>("names")!!.toSet(),
                ) { done, total ->
                    activity.runOnUiThread {
                        channel.invokeMethod(
                            "zipRemoveProgress",
                            mapOf("done" to done, "total" to total),
                        )
                    }
                }
                // The archive's size changed; keep MediaStore in step.
                FilesNative.scan(activity, listOf(path))
                remaining
            }
            "videoFrame" -> background(result) {
                FilesNative.videoFrame(call.argument<String>("path")!!, call.argument<Int>("px")!!)
            }
            "setGestureExclusion" -> {
                // Areas in window pixels where Android's back swipe is off,
                // such as the scroll handle on the right edge.
                val rects = call.argument<List<List<Int>>>("rects").orEmpty()
                activity.window.decorView.systemGestureExclusionRects =
                    rects.map { Rect(it[0], it[1], it[2], it[3]) }
                result.success(null)
            }
            "thumbnail" -> background(result, thumbs) {
                FilesNative.thumbnail(
                    activity,
                    call.argument<String>("path")!!,
                    call.argument<Int>("px")!!,
                )
            }
            "videoFramesOpen" -> {
                val id = nextFrameReader.incrementAndGet()
                frameReaders[id] = VideoFrameReader(
                    call.argument<String>("path")!!,
                    call.argument<Int>("px")!!,
                )
                result.success(id)
            }
            "videoFrameIn" -> background(result, frames) {
                frameReaders[call.argument<Int>("id")!!]?.frameIn(
                    call.argument<Number>("from")!!.toLong(),
                    call.argument<Number>("until")!!.toLong(),
                )?.let { (ms, jpeg) -> mapOf("ms" to ms, "jpeg" to jpeg) }
            }
            "videoFramesClose" -> {
                // Idle readers go now; one mid-read goes as it finishes.
                frameReaders.remove(call.argument<Int>("id")!!)?.close()
                result.success(null)
            }
            "pdfPage" -> background(result) {
                FilesNative.pdfPage(
                    call.argument<String>("path")!!,
                    call.argument<Int>("index")!!,
                    call.argument<Int>("width")!!,
                )
            }
            "takeoutStart" -> background(result) {
                val importer = TakeoutImporter(activity) { p ->
                    activity.runOnUiThread { channel.invokeMethod("takeoutProgress", p) }
                }
                takeout = importer
                try {
                    importer.run(call.argument<String>("path")!!)
                } finally {
                    takeout = null
                }
            }
            "takeoutRepairDates" -> background(result) { TakeoutDates.repair(activity) }
            "takeoutCancel" -> {
                takeout?.cancelled = true
                result.success(null)
            }
            "takeoutReviews" -> background(result) {
                val all = TakeoutImporter.readReviews(activity)
                (0 until all.length()).map { i ->
                    val o = all.getJSONObject(i)
                    o.keys().asSequence().associateWith { k -> o.get(k).takeIf { it != org.json.JSONObject.NULL } }
                }
            }
            "takeoutResolve" -> background(result) {
                val id = call.argument<String>("id")!!
                val keepTakeout = call.argument<Boolean>("keepTakeout")!!
                val item = TakeoutImporter.findReview(activity, id)
                if (item != null && keepTakeout) TakeoutImporter.publishStaged(activity, item)
                TakeoutImporter.dropReview(activity, id)
                null
            }
            // Starts a save in SaveService; its progress and end come as
            // cutProgress and cutDone events (SaveJob).
            "cutVideo" -> {
                if (SaveJob.running) {
                    result.error("busy", "A video is already being saved", null)
                    return
                }
                val keep = call.argument<List<List<Number>>>("keep")!!.map { it[0].toLong() to it[1].toLong() }
                SaveService.start(
                    activity,
                    call.argument<String>("id")!!.toLong(),
                    keep,
                    call.argument<Boolean>("replace")!!,
                    call.argument<List<Number>>("crop")?.map { it.toFloat() }?.toFloatArray(),
                    call.argument<String>("name")!!,
                )
                result.success(null)
            }
            "cutCancel" -> {
                SaveJob.cancel()
                result.success(null)
            }
            "cutStatus" -> result.success(SaveJob.status())
            "watching" -> {
                val on = call.argument<Boolean>("on")!!
                SaveThrottle.watching = on
                awakeForVideo = on
                keepAwake()
                result.success(null)
            }
            // Asked when a save is first left to run in the background, so
            // its notification can show; Android itself stops asking after
            // two refusals.
            "askNotifications" -> {
                val permission = android.Manifest.permission.POST_NOTIFICATIONS
                if (android.os.Build.VERSION.SDK_INT >= 33 &&
                    activity.checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED
                ) {
                    activity.requestPermissions(arrayOf(permission), 4108)
                }
                result.success(null)
            }
            "keepScreenOn" -> {
                awakeForImport = call.argument<Boolean>("on")!!
                keepAwake()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Trashes (or restores) what MediaStore can, after setting aside rows
     * it cannot: a row whose file is gone is dropped when trashing, and a
     * row that no longer exists is skipped. Replies with the ids that left
     * (or came back to) the library.
     */
    private fun setTrashed(
        ids: List<String>,
        videos: List<Boolean>,
        value: Boolean,
        result: MethodChannel.Result,
    ) {
        io.execute {
            try {
                val paths = MediaRequests.paths(activity, ids)
                val dropped = if (value) MediaRequests.dropMissing(activity, paths) else emptyList()
                val ask = ids.indices.filter { ids[it] in paths && ids[it] !in dropped }
                activity.runOnUiThread {
                    if (ask.isEmpty()) {
                        result.success(dropped)
                        return@runOnUiThread
                    }
                    val askIds = ask.map { ids[it] }
                    try {
                        MediaRequests.trash(activity, askIds, ask.map { videos[it] }, value) { ok ->
                            result.success(if (ok) dropped + askIds else dropped)
                        }
                    } catch (e: Exception) {
                        result.error("trash_failed", e.message, null)
                    }
                }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("trash_failed", e.message, null) }
            }
        }
    }

    private fun background(
        result: MethodChannel.Result,
        pool: ExecutorService = io,
        work: () -> Any?,
    ) {
        pool.execute {
            try {
                // A Unit result can't cross the channel; replying with it
                // throws on the main thread and takes the whole app down.
                val value = work().takeUnless { it == Unit }
                activity.runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("native_failed", e.message, null) }
            }
        }
    }

    /** Camera details for the viewer's details sheet. Missing tags are left out. */
    private fun exif(path: String): Map<String, Any> {
        val e = ExifInterface(path)
        val out = mutableMapOf<String, Any>()
        e.getAttribute(ExifInterface.TAG_MAKE)?.let { out["make"] = it.trim() }
        e.getAttribute(ExifInterface.TAG_MODEL)?.let { out["model"] = it.trim() }
        e.getAttributeDouble(ExifInterface.TAG_F_NUMBER, -1.0).takeIf { it > 0 }
            ?.let { out["fNumber"] = it }
        e.getAttributeDouble(ExifInterface.TAG_EXPOSURE_TIME, -1.0).takeIf { it > 0 }
            ?.let { out["exposure"] = it }
        e.getAttributeInt(ExifInterface.TAG_ISO_SPEED_RATINGS, -1).takeIf { it > 0 }
            ?.let { out["iso"] = it }
        e.getAttributeDouble(ExifInterface.TAG_FOCAL_LENGTH, -1.0).takeIf { it > 0 }
            ?.let { out["focalLength"] = it }
        return out
    }
}
