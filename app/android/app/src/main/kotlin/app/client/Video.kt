package app.client

import android.content.Context
import android.net.Uri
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
import java.io.File

/** Makes a video small enough to send: 720p. Talks to lib/files/shrink.dart. */
@OptIn(UnstableApi::class)
object Video {
    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "dispatch/video").setMethodCallHandler { call, result ->
            val from = call.argument<String>("from")
            val to = call.argument<String>("to")
            if (call.method != "shrink" || from == null || to == null) return@setMethodCallHandler result.notImplemented()
            try {
                shrink(context, from, to) { result.success(it) }
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun shrink(context: Context, from: String, to: String, done: (Boolean) -> Unit) {
        val encoders = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(2_500_000).build())
            .build()
        val video = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(from))))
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
