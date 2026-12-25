package app.client

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONException
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Notifications. Talks to lib/push/push.dart; on the main thread, but for show and clear. */
object Push {
    const val PERMISSION = 71
    private const val SESSIONS = "sessions"
    private const val PEOPLE = "people"
    private const val ALERTS = "alerts"

    private var activity: Activity? = null
    private var channel: MethodChannel? = null
    private var waiting: MethodChannel.Result? = null

    /** Dart is listening. A tap that came before waits. */
    private var started = false
    private var tap: Map<String, String>? = null

    @Volatile var inFront = false
    @Volatile private var showing: String? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        this.activity = activity
        started = false
        channel = MethodChannel(messenger, "dispatch/push").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        // Up to 0.8.0 this kept the server's address and token,
                        // to answer from a notification.
                        activity.getSharedPreferences("push", Context.MODE_PRIVATE).edit().clear().apply()
                        waiting?.success(false)
                        waiting = result
                        if (Build.VERSION.SDK_INT >= 33 && !allowed(activity)) {
                            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION)
                        } else {
                            asked(activity)
                        }
                    }
                    "showing" -> {
                        showing = call.arguments as String?
                        if (inFront) showing?.let { clear(activity, it) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach(activity: Activity) {
        if (this.activity !== activity) return
        this.activity = null
        channel = null
        waiting = null
        started = false
        showing = null
    }

    fun asked(context: Context) {
        started = true
        val ok = allowed(context)
        waiting?.success(ok)
        waiting = null
        tap?.let { channel?.invokeMethod("tapped", it) }
        tap = null
        if (!ok) return
        FirebaseMessaging.getInstance().token.addOnSuccessListener { token(it) }
    }

    /**
     * Asks the chats for what a message says, to answer or to mark as read
     * (askChats in lib/push/reader.dart): those of the app while it runs, else
     * the [Reader]'s. On the main thread.
     */
    fun chats(context: Context, what: String, about: Map<String, String>, done: (String?) -> Unit) {
        val app = channel
        if (app != null) ask(app, what, about, done) else Reader.ask(context, what, about, done)
    }

    fun ask(channel: MethodChannel?, what: String, about: Map<String, String>, done: (String?) -> Unit) {
        if (channel == null) return done(null)
        channel.invokeMethod(what, about, answer { done(it as? String) })
    }

    fun answer(done: (Any?) -> Unit) = object : MethodChannel.Result {
        override fun success(result: Any?) = done(result)
        override fun error(code: String, message: String?, details: Any?) = done(null)
        override fun notImplemented() = done(null)
    }

    fun token(token: String) {
        if (started) channel?.invokeMethod("token", token)
    }

    fun tapped(intent: Intent) {
        val kind = intent.getStringExtra("kind") ?: return
        val about = mapOf("kind" to kind, "session" to (intent.getStringExtra("session") ?: ""))
        if (started) channel?.invokeMethod("tapped", about) else tap = about
    }

    /** The app is in front. Notifications stay until their chat is opened. */
    fun active(context: Context) {
        inFront = true
        showing?.let { clear(context, it) }
    }

    private fun allowed(context: Context) = manager(context).areNotificationsEnabled()

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    /** Those of a chat, or with an empty [session] the alerts'. */
    fun clear(context: Context, session: String) {
        val manager = manager(context)
        for (n in manager.activeNotifications) {
            if (n.tag?.startsWith("$session|") == true) manager.cancel(n.tag, n.id)
        }
    }

    fun show(context: Context, kind: String, session: String, id: String, title: String, body: String) {
        if (inFront && session.isNotEmpty() && session == showing) return
        val manager = manager(context)
        // A session's messages share one notification. A prompt has its own.
        val chat = kind == "message" || kind == "person"
        val tag = if (chat) "$session|" else "$session|$id"
        val builder = builder(context, manager, kind, session, tag, title, body)
        if (chat) {
            stack(manager, tag, title, body, builder)
            actions(context, kind, session, id, tag, title, builder)
        }
        manager.notify(tag, 1, builder.build())
    }

    private fun builder(context: Context, manager: NotificationManager, kind: String, session: String, tag: String, title: String, body: String): Notification.Builder {
        val into = if (kind == "alert") ALERTS else if (session.contains("@")) PEOPLE else SESSIONS
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannels(
                listOf(
                    NotificationChannel(SESSIONS, "Agents", NotificationManager.IMPORTANCE_HIGH),
                    NotificationChannel(PEOPLE, "People", NotificationManager.IMPORTANCE_HIGH),
                    NotificationChannel(ALERTS, "Alerts", NotificationManager.IMPORTANCE_HIGH),
                ),
            )
            Notification.Builder(context, into)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        // The data keeps the intents of different notifications apart.
        val data = Uri.fromParts("dispatch", tag, null)
        val open = Intent(context, MainActivity::class.java).setData(data)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("kind", kind).putExtra("session", session)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        return builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(if (kind == "alert") Notification.CATEGORY_STATUS else Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
    }

    private fun actions(context: Context, kind: String, session: String, id: String, tag: String, title: String, builder: Notification.Builder) {
        fun intent(what: String, flags: Int) = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, AnswerReceiver::class.java).setAction(what).setData(Uri.fromParts("dispatch", tag, null))
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                .putExtra("kind", kind).putExtra("session", session).putExtra("id", id).putExtra("title", title),
            flags or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Android fills in what was typed.
        val typed = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val reply = Notification.Action.Builder(null, "Reply", intent("reply", typed))
            .addRemoteInput(RemoteInput.Builder("text").setLabel("Message").build())
        val read = Notification.Action.Builder(null, "Mark as read", intent("read", PendingIntent.FLAG_IMMUTABLE))
        if (Build.VERSION.SDK_INT >= 28) {
            reply.setSemanticAction(Notification.Action.SEMANTIC_ACTION_REPLY)
            read.setSemanticAction(Notification.Action.SEMANTIC_ACTION_MARK_AS_READ)
        }
        // Not by whoever picks up the locked phone.
        if (Build.VERSION.SDK_INT >= 31) {
            reply.setAuthenticationRequired(true)
            read.setAuthenticationRequired(true)
        }
        builder.addAction(reply.build()).addAction(read.build())
    }

    /** In place of a chat's notification: what became of the answer typed there. */
    fun note(context: Context, kind: String, session: String, title: String, words: String) {
        val manager = manager(context)
        val tag = "$session|"
        manager.notify(tag, 1, builder(context, manager, kind, session, tag, title, words).setOnlyAlertOnce(true).build())
    }

    /** Adds a message to those the session's notification already shows. */
    private fun stack(manager: NotificationManager, tag: String, title: String, body: String, builder: Notification.Builder) {
        val old = manager.activeNotifications.firstOrNull { it.tag == tag }?.notification?.extras
        val texts = (old?.getStringArrayList("texts") ?: arrayListOf()).apply { add(body) }
        val times = (old?.getLongArray("times") ?: longArrayOf()) + System.currentTimeMillis()
        val count = (old?.getInt("count") ?: 0) + 1
        val from = maxOf(0, texts.size - 8) // more would not be shown
        val shown = ArrayList(texts.subList(from, texts.size))
        val at = times.copyOfRange(from, times.size)
        val style = if (Build.VERSION.SDK_INT >= 28) {
            val session = Person.Builder().setName(title).build()
            Notification.MessagingStyle(Person.Builder().setName("You").build()).also {
                shown.forEachIndexed { i, text -> it.addMessage(text, at[i], session) }
            }
        } else {
            @Suppress("DEPRECATION")
            Notification.MessagingStyle("You").also {
                shown.forEachIndexed { i, text -> it.addMessage(text, at[i], title) }
            }
        }
        builder.setStyle(style).setNumber(count).setShowWhen(true).setWhen(at.last())
            .addExtras(Bundle().apply {
                putStringArrayList("texts", shown)
                putLongArray("times", at)
                putInt("count", count)
            })
    }
}

/** The buttons on a chat's notification. */
class AnswerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val what = intent.action ?: return
        val session = intent.getStringExtra("session") ?: return
        val kind = intent.getStringExtra("kind") ?: return
        val title = intent.getStringExtra("title") ?: ""
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence("text")?.toString()?.trim() ?: ""
        if (what == "reply" && text.isEmpty()) return Push.clear(context, session)
        // Android gives this about ten seconds.
        val pending = goAsync()
        var over = false
        val done = { result: String? ->
            if (!over) {
                over = true
                when {
                    what == "read" || result == "sent" -> Push.clear(context, session)
                    result == "failed" -> Push.note(context, kind, session, title, "Could not be sent: $text")
                    result == "waiting" -> Push.note(context, kind, session, title, "Not sent yet: it goes out when you open Dispatch.")
                    else -> Push.note(context, kind, session, title, "Open Dispatch to check that this was sent: $text")
                }
                pending.finish()
            }
        }
        val about = mapOf("session" to session, "id" to (intent.getStringExtra("id") ?: ""), "text" to text)
        try {
            Push.chats(context, what, about, done)
        } catch (_: Exception) {
            done(null)
        }
        // It may still have been kept, but nobody could say so in time.
        Handler(Looper.getMainLooper()).postDelayed({ done(null) }, 9_000)
    }
}

class PushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        Handler(Looper.getMainLooper()).post { Push.token(token) }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val d = message.data
        val session = d["session"] ?: ""
        when (val kind = d["kind"]) {
            null -> return
            // With the id of a call: only that is over.
            "clear" -> (d["id"] ?: "").let { if (Ring.ends(it)) Ring.ended(this, it) else Push.clear(this, session) }
            else -> {
                val id = d["id"] ?: ""
                if (kind == "person" && Ring.ends(id)) Ring.ended(this, id)
                if (kind == "person" && muted(session)) return
                if (kind == "person" && Ring.starts(id)) return Ring.start(this, session, id, d["title"] ?: "")
                val body = d["body"] ?: ""
                // All the server can say of an encrypted one.
                val text = if (kind == "person" && body == "New message" && wanted()) read(session, id) else null
                Push.show(this, kind, session, id, d["title"] ?: "", text ?: if (kind == "person" && Ring.missed(id)) "📞 Missed call" else body)
            }
        }
    }

    private fun settings() = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    /** Noted by lib/push/muted.dart. */
    private fun muted(session: String) = try {
        JSONObject(settings().getString("flutter.muted_chats", null) ?: "{}").optLong(session) > System.currentTimeMillis()
    } catch (_: JSONException) {
        false
    }

    /** The switch in the app's settings: lib/push/reader.dart. */
    private fun wanted() = settings().getBoolean("flutter.push_texts", false)

    /** Not on the main thread. Android gives this about ten seconds. */
    private fun read(session: String, id: String): String? {
        val answered = CountDownLatch(1)
        val text = AtomicReference<String?>()
        Handler(Looper.getMainLooper()).post {
            try {
                Push.chats(this, "text", mapOf("session" to session, "id" to id)) {
                    text.set(it)
                    answered.countDown()
                }
            } catch (_: Exception) {
                answered.countDown() // the notification matters more
            }
        }
        answered.await(9, TimeUnit.SECONDS)
        return text.get()
    }
}
