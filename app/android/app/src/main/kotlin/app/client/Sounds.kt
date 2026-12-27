package app.client

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** The short sounds of the games. Talks to lib/sound/sounds.dart. */
object Sounds {
    private val pool by lazy {
        SoundPool.Builder().setMaxStreams(12).setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        ).build()
    }
    private val ids = HashMap<String, Int>()
    private val work = Executors.newSingleThreadExecutor()

    fun attach(context: Context, messenger: BinaryMessenger) {
        val audio = context.getSystemService(AudioManager::class.java)
        MethodChannel(messenger, "dispatch/sounds").setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> {
                    val all = call.arguments<Map<String, ByteArray>>()!!
                    work.execute {
                        try {
                            val folder = File(context.cacheDir, "sounds").apply { mkdirs() }
                            for ((name, bytes) in all) if (name !in ids) {
                                val file = File(folder, "$name.wav").apply { writeBytes(bytes) }
                                ids[name] = pool.load(file.path, 1)
                            }
                        } catch (_: Exception) {
                            // Then those are missing.
                        }
                    }
                    result.success(null)
                }
                "play" -> {
                    val (name, loud, side) = call.arguments<List<Any>>()!!
                    // A game is quiet when the phone is.
                    if (audio.ringerMode == AudioManager.RINGER_MODE_NORMAL) work.execute {
                        val volume = (loud as Double).toFloat()
                        val way = (side as Double).toFloat() * 0.6f
                        ids[name]?.let { pool.play(it, volume * minOf(1f, 1 - way), volume * minOf(1f, 1 + way), 1, 0, 1f) }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
