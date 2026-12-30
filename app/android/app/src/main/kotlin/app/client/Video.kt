package app.client

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min

/** Makes a video small enough to send: 720p, cuts it, and takes pictures from it. Talks to lib/files/shrink.dart. */
@OptIn(UnstableApi::class)
object Video {
    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "dispatch/video").setMethodCallHandler { call, result ->
            val from = call.argument<String>("from")
            if (call.method == "frames" && from != null) {
                val count = call.argument<Int>("count") ?: 1
                val side = call.argument<Int>("side") ?: 240
                thread {
                    val frames = frames(from, count, side)
                    Handler(Looper.getMainLooper()).post { result.success(frames) }
                }
                return@setMethodCallHandler
            }
            val to = call.argument<String>("to")
            if (call.method != "shrink" || from == null || to == null) return@setMethodCallHandler result.notImplemented()
            try {
                val item = MediaItem.Builder().setUri(Uri.fromFile(File(from)))
                val start = call.argument<Int>("start")
                val end = call.argument<Int>("end")
                if (start != null && end != null) {
                    item.setClippingConfiguration(
                        MediaItem.ClippingConfiguration.Builder()
                            .setStartPositionMs(start.toLong()).setEndPositionMs(end.toLong()).build()
                    )
                }
                shrink(context, item.build(), to, call.argument<Boolean>("mute") == true) { result.success(it) }
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun frames(from: String, count: Int, side: Int): List<ByteArray> {
        val video = MediaMetadataRetriever()
        return try {
            video.setDataSource(from)
            val long = (video.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0) * 1000
            (0 until count).mapNotNull { i ->
                // The very first is often black.
                val at = if (count == 1) min(long / 2, 1_000_000) else long * (2 * i + 1) / (2 * count)
                val near = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                val frame = if (Build.VERSION.SDK_INT >= 27) {
                    video.getScaledFrameAtTime(at, near, side, side)
                } else {
                    video.getFrameAtTime(at, near)?.let {
                        val by = min(1f, side.toFloat() / max(it.width, it.height))
                        Bitmap.createScaledBitmap(it, max(1, (it.width * by).toInt()), max(1, (it.height * by).toInt()), true)
                    }
                } ?: return@mapNotNull null
                ByteArrayOutputStream().also { frame.compress(Bitmap.CompressFormat.JPEG, 80, it) }.toByteArray()
            }
        } catch (_: Exception) {
            listOf()
        } finally {
            video.release()
        }
    }

    private fun shrink(context: Context, from: MediaItem, to: String, mute: Boolean, done: (Boolean) -> Unit) {
        val encoders = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(2_500_000).build())
            .build()
        val video = EditedMediaItem.Builder(from)
            .setRemoveAudio(mute)
            .setEffects(Effects(listOf(), listOf(Presentation.createForShortSide(720))))
            .build()
        Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(encoders)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, result: ExportResult) = done(true)
                override fun onError(composition: Composition, result: ExportResult, exception: ExportException) = done(false)
            })
            .build()
            .start(video, to)
    }
}
