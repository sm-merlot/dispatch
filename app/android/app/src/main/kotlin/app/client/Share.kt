package app.client

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread

/** What other apps shared, kept until the Dart side takes it. */
object Share {
    private var channel: MethodChannel? = null
    private var waiting: Map<String, Any?>? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "dispatch/share").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(waiting)
                    waiting = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel = null
    }

    fun give(shared: Map<String, Any?>) {
        waiting = shared
        channel?.invokeMethod("shared", null)
    }
}

/**
 * Where the share menu leads. Android would start another copy of the app
 * inside the one that shares; this copies the files, which only this activity
 * may read, and goes on to the app itself.
 */
class ShareActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val sent = intent
        val main = Handler(Looper.getMainLooper())
        thread {
            val shared = mapOf(
                "text" to sent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(),
                "files" to files(sent),
            )
            main.post {
                Share.give(shared)
                startActivity(Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                finish()
            }
        }
    }

    private fun files(sent: Intent): List<Map<String, String?>> {
        val folder = File(cacheDir, "shared")
        folder.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - DAY }?.forEach { it.deleteRecursively() }
        @Suppress("DEPRECATION")
        val uris = if (sent.action == Intent.ACTION_SEND_MULTIPLE) {
            sent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList<Uri>()
        } else {
            listOfNotNull(sent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        }
        return uris.filter(::allowed).take(MOST).map { uri ->
            val type = contentResolver.getType(uri)
            val copy = File(File(folder, UUID.randomUUID().toString()), name(uri))
            try {
                copy.parentFile?.mkdirs()
                contentResolver.openInputStream(uri)?.use { from ->
                    copy.outputStream().use { to ->
                        val buffer = ByteArray(1 shl 16)
                        var total = 0L
                        // The server refuses files far smaller than this.
                        while (total < LARGEST) {
                            val n = from.read(buffer)
                            if (n < 0) break
                            to.write(buffer, 0, n)
                            total += n
                        }
                    }
                }
            } catch (_: Exception) {
                // The app says it can't read the file.
                copy.delete()
            }
            mapOf("path" to copy.path, "mime" to type)
        }
    }

    /**
     * Not a path, nor a provider of our own: those would be this app's private
     * files. Except for the one that holds only what the user last shared from
     * here, such as a backup that is to go into a chat.
     */
    private fun allowed(uri: Uri) = uri.scheme == "content" &&
        (uri.host?.startsWith(packageName) == false || uri.host == "$packageName.flutter.share_provider")

    /** The file's own name, safe as the last part of a path. */
    private fun name(uri: Uri): String {
        val given = try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
        val safe = (given ?: "").replace(Regex("[/\\\\\\p{Cntrl}]"), "_").trim().trimStart('.').takeLast(100)
        return safe.ifEmpty { "file" }
    }

    private companion object {
        const val DAY = 24 * 3600 * 1000L
        const val MOST = 20
        const val LARGEST = 200L * 1024 * 1024
    }
}
