package my.minned.fotos

import android.content.Context
import android.provider.MediaStore

/**
 * Every photo's and video's file size, by MediaStore id. photo_manager reads
 * sizes one file at a time, a channel call each; MediaStore already holds
 * them, so one query answers for the whole library.
 */
object MediaSizes {
    fun all(context: Context): Map<String, Long> {
        val out = HashMap<String, Long>()
        context.contentResolver.query(
            MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL),
            arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.SIZE),
            "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (?, ?)",
            arrayOf(
                MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
                MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
            ),
            null,
        )?.use { c ->
            while (c.moveToNext()) out[c.getLong(0).toString()] = c.getLong(1)
        }
        return out
    }
}
