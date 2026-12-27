package app.client

import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.Manifest.permission.READ_MEDIA_IMAGES
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread

/** The photo just taken, to offer it in a chat. Only once the user allowed it. */
object Photos {
    const val PERMISSION = 72
    private val main = Handler(Looper.getMainLooper())
    private var asking: MethodChannel.Result? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        // Google Play lets only galleries see all photos.
        if (BuildConfig.PLAY) return
        MethodChannel(messenger, "dispatch/photos").setMethodCallHandler { call, result ->
            // Older ones don't say which folder a picture is in.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return@setMethodCallHandler result.notImplemented()
            when (call.method) {
                "allowed" -> result.success(allowed(activity))
                "ask" -> when {
                    allowed(activity) -> result.success(true)
                    asking != null -> result.success(false)
                    else -> {
                        asking = result
                        activity.requestPermissions(arrayOf(permission), PERMISSION)
                    }
                }
                "latest" -> away(result) { latest(activity.applicationContext, call.arguments as Number) }
                "copy" -> away(result) { copy(activity.applicationContext, call.arguments as Number) }
                else -> result.notImplemented()
            }
        }
    }

    fun asked(activity: Activity) {
        asking?.success(allowed(activity))
        asking = null
    }

    private val permission
        get() = if (Build.VERSION.SDK_INT >= 33) READ_MEDIA_IMAGES else READ_EXTERNAL_STORAGE

    /** To all photos: with only some of them, a new one is not among them. */
    private fun allowed(context: Context) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun away(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            val found = try {
                work()
            } catch (_: Exception) {
                null // Deleted meanwhile, or no longer allowed.
            }
            main.post { result.success(found) }
        }
    }

    private fun uri(id: Long) = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)

    /** The newest photo from the camera since a time in seconds. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun latest(context: Context, since: Number): Map<String, Any>? {
        if (!allowed(context)) return null
        val id = context.contentResolver.query(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            arrayOf(MediaStore.Images.Media._ID),
            "${MediaStore.Images.Media.DATE_ADDED} >= ? AND ${MediaStore.Images.Media.RELATIVE_PATH} LIKE 'DCIM/%'" +
                " AND ${MediaStore.Images.Media.RELATIVE_PATH} NOT LIKE '%Screenshots%'",
            arrayOf("${since.toLong()}"),
            "${MediaStore.Images.Media.DATE_ADDED} DESC, ${MediaStore.Images.Media._ID} DESC",
        )?.use { if (it.moveToFirst()) it.getLong(0) else null } ?: return null
        val small = ByteArrayOutputStream()
        context.contentResolver.loadThumbnail(uri(id), Size(192, 192), null).compress(Bitmap.CompressFormat.JPEG, 85, small)
        return mapOf("id" to id, "thumbnail" to small.toByteArray())
    }

    /** Android leaves out where it was taken. The app deletes the copy. */
    private fun copy(context: Context, photo: Number): Map<String, String?>? {
        val uri = uri(photo.toLong())
        val type = context.contentResolver.getType(uri)
        val end = when (type) {
            "image/png" -> "png"
            "image/webp" -> "webp"
            "image/heic", "image/heif" -> "heic"
            else -> "jpg"
        }
        val file = File(File(File(context.cacheDir, "shared"), UUID.randomUUID().toString()), "photo.$end")
        file.parentFile?.mkdirs()
        context.contentResolver.openInputStream(uri)?.use { from -> file.outputStream().use { from.copyTo(it) } } ?: return null
        return mapOf("path" to file.path, "mime" to type)
    }
}
