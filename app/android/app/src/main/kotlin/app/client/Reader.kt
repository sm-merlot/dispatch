package app.client

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Runs the app's chats without its interface, to read a message for its
 * notification, or to answer from it: lib/push/reader.dart. All of it on the main thread.
 *
 * Never while the app itself has its chats open: both would use the same
 * encryption keys. The app asks for [close] before it opens them, and is asked
 * itself while it runs (Push.chats).
 */
object Reader {
    const val CHANNEL = "dispatch/reader"
    private const val IDLE = 3_000L
    private const val CLOSING = 3_000L

    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var ready = false
    private val asked = mutableListOf<() -> Unit>()
    private var busy = 0
    private val closed = mutableListOf<() -> Unit>()
    private var closing = false
    private val idle = Runnable { close {} }

    fun ask(context: Context, what: String, about: Map<String, String>, done: (String?) -> Unit) {
        // One that is about to go takes no more.
        if (closing) return done(null)
        main.removeCallbacks(idle)
        if (engine == null) start(context.applicationContext)
        busy++
        val ask = {
            Push.ask(channel, what, about) {
                busy--
                if (busy == 0 && engine != null && !closing) main.postDelayed(idle, IDLE)
                done(it)
            }
        }
        if (ready) ask() else asked.add(ask)
    }

    private fun start(context: Context) {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationComplete(context, null)
        val engine = FlutterEngine(context)
        this.engine = engine
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                result.success(null) // "free" too: this is the only one
                if (call.method == "ready" && this@Reader.engine === engine) {
                    ready = true
                    val all = asked.toList()
                    asked.clear()
                    all.forEach { it() }
                }
            }
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "notificationMain"),
        )
    }

    /** [done] once its chats are closed, at once when there are none. */
    fun close(done: () -> Unit) {
        val engine = engine ?: return done()
        closed.add(done)
        if (closing) return
        closing = true
        main.removeCallbacks(idle)
        var gone = false
        val end = Runnable {
            if (gone) return@Runnable
            gone = true
            // Also ends a chat that didn't answer.
            engine.destroy()
            this.engine = null
            channel = null
            ready = false
            closing = false
            busy = 0
            asked.clear() // they give up by themselves
            val all = closed.toList()
            closed.clear()
            all.forEach { it() }
        }
        main.postDelayed(end, CLOSING)
        if (!ready) return end.run()
        channel?.invokeMethod("close", null, Push.answer { end.run() })
    }
}
