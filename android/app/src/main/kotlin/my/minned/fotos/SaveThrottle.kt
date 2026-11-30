package my.minned.fotos

import android.content.Context
import android.media.metrics.LogSessionId
import android.os.SystemClock
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.Format
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Codec
import androidx.media3.transformer.DefaultDecoderFactory

/**
 * Slows a save down while a video plays in fotos.
 *
 * Saving and playing share the phone's video chip. A 4K save at full speed
 * takes most of it, and the video being watched gets its frames late and
 * stutters (on the Pixel 9 Pro, 26 picture changes a second instead of 80).
 * While [watching] is set, each frame the save decodes waits until [GAP_MS]
 * has passed since the one before. When playback stops, the next frame goes
 * straight through again.
 */
@OptIn(UnstableApi::class)
object SaveThrottle {
    @Volatile
    var watching = false

    private const val GAP_MS = 50L

    fun decoders(context: Context): Codec.DecoderFactory {
        val inner = DefaultDecoderFactory.Builder(context).build()
        return object : Codec.DecoderFactory {
            override fun createForAudioDecoding(format: Format, logSessionId: LogSessionId?): Codec =
                inner.createForAudioDecoding(format, logSessionId)

            override fun createForVideoDecoding(
                format: Format,
                outputSurface: Surface,
                requestSdrToneMapping: Boolean,
                logSessionId: LogSessionId?,
            ): Codec = Paced(inner.createForVideoDecoding(format, outputSurface, requestSdrToneMapping, logSessionId))
        }
    }

    private class Paced(private val codec: Codec) : Codec by codec {
        private var last = 0L

        override fun getMaxPendingFrameCount(): Int = codec.maxPendingFrameCount

        override fun releaseOutputBuffer(render: Boolean) {
            pace()
            codec.releaseOutputBuffer(render)
        }

        override fun releaseOutputBuffer(renderPresentationTimeUs: Long) {
            pace()
            codec.releaseOutputBuffer(renderPresentationTimeUs)
        }

        private fun pace() {
            if (watching) {
                val wait = last + GAP_MS - SystemClock.elapsedRealtime()
                if (wait > 0) Thread.sleep(wait)
            }
            last = SystemClock.elapsedRealtime()
        }
    }
}
