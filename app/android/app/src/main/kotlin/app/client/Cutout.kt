package app.client

import android.content.Context
import android.graphics.BitmapFactory
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.Subject
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Finds who or what is in front in a picture, on the device. Talks to lib/stickers/cut.dart. */
object Cutout {
    private val segmenter by lazy {
        SubjectSegmentation.getClient(
            SubjectSegmenterOptions.Builder().enableMultipleSubjects(
                SubjectSegmenterOptions.SubjectResultOptions.Builder().enableConfidenceMask().build()
            ).build()
        )
    }

    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "dispatch/cutout").setMethodCallHandler { call, result ->
            when (call.method) {
                "can" -> result.success(true)
                "cut" -> {
                    val bytes = call.arguments as? ByteArray
                    val picture = bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
                        ?: return@setMethodCallHandler result.error("failed", null, null)
                    segmenter.process(InputImage.fromBitmap(picture, 0))
                        .addOnSuccessListener { found ->
                            thread {
                                val masks = found.subjects.mapNotNull { mask(it, picture.width, picture.height) }
                                android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(masks) }
                            }
                        }
                        .addOnFailureListener { e ->
                            if ((e as? MlKitException)?.errorCode == MlKitException.UNAVAILABLE) {
                                // Google Play has not brought it yet.
                                ModuleInstall.getClient(context)
                                    .installModules(ModuleInstallRequest.newBuilder().addApi(segmenter).build())
                                result.error("later", null, null)
                            } else {
                                result.error("failed", e.message, null)
                            }
                        }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A byte a pixel, as large as the picture. */
    private fun mask(subject: Subject, width: Int, height: Int): ByteArray? {
        val sure = subject.confidenceMask ?: return null
        sure.rewind()
        val bytes = ByteArray(width * height)
        for (y in subject.startY until subject.startY + subject.height) {
            for (x in subject.startX until subject.startX + subject.width) {
                val much = sure.get()
                if (x in 0 until width && y in 0 until height) bytes[y * width + x] = (much.coerceIn(0f, 1f) * 255).toInt().toByte()
            }
        }
        return bytes
    }
}
