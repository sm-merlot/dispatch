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
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** Notifications. Talks to lib/push/push.dart; on the main thread, but for show and clear. */
object Push {
    const val PERMISSION = 71
    private const val SESSIONS = "sessions"
    private const val PEOPLE = "people"
    private const val ALERTS = "alerts"
    const val REPLY = "reply"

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
                        prefs(activity).edit()
                            .putString("url", call.argument<String>("url"))
                            .putString("token", call.argument<String>("token"))
                            .apply()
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

    fun token(token: String) {
        if (started) channel?.invokeMethod("token", token)
    }

    fun tapped(intent: Intent) {
        val kind = intent.getStringExtra("kind") ?: return
        val about = mapOf("kind" to kind, "session" to (intent.getStringExtra("session") ?: ""))
        if (started) channel?.invokeMethod("tapped", about) else tap = about
    }

    /** The app is in front: it shows all there is to know. */
    fun active(context: Context) {
        inFront = true
        manager(context).cancelAll()
    }

    private fun allowed(context: Context) = manager(context).areNotificationsEnabled()

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun prefs(context: Context) = context.getSharedPreferences("push", Context.MODE_PRIVATE)

    fun clear(context: Context, session: String) {
        val manager = manager(context)
        for (n in manager.activeNotifications) {
            if (n.tag?.startsWith("$session|") == true) manager.cancel(n.tag, n.id)
        }
    }

    fun show(context: Context, kind: String, session: String, id: String, title: String, body: String) {
        if (inFront && session.isNotEmpty() && session == showing) return
        val manager = manager(context)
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
        // A session's messages share one notification. A prompt has its own.
        val chat = kind == "message" || kind == "person"
        val tag = if (chat) "$session|" else "$session|$id"
        // The data keeps the intents of different notifications apart.
        val data = Uri.fromParts("dispatch", tag, null)
        val open = Intent(context, MainActivity::class.java).setData(data)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("kind", kind).putExtra("session", session)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(if (kind == "alert") Notification.CATEGORY_STATUS else Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
        if (chat) {
            stack(manager, tag, title, body, builder)
        }
        // Not to people: a reply goes through the board server, which must not read those.
        if (kind == "message") {
            val reply = Intent(context, AnswerReceiver::class.java).setAction(REPLY).setData(data).putExtra("session", session)
            // Mutable: Android puts the text in.
            val mutable = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val action = Notification.Action.Builder(null, "Reply", PendingIntent.getBroadcast(context, 0, reply, mutable))
                .addRemoteInput(RemoteInput.Builder(REPLY).setLabel("Message").build())
            if (Build.VERSION.SDK_INT >= 31) action.setAuthenticationRequired(true)
            builder.addAction(action.build())
        }
        if (kind == "prompt") {
            for ((answer, label) in listOf("yes" to "Yes", "no" to "No")) {
                val press = Intent(context, AnswerReceiver::class.java).setAction(answer).setData(data)
                    .putExtra("session", session).putExtra("id", id)
                val action = Notification.Action.Builder(null, label, PendingIntent.getBroadcast(context, 0, press, flags))
                // Yes runs a command: not from a locked phone.
                if (Build.VERSION.SDK_INT >= 31 && answer == "yes") action.setAuthenticationRequired(true)
                builder.addAction(action.build())
            }
        }
        manager.notify(tag, 1, builder.build())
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

    /** Takes away a notification that was replied on. Newer Androids keep one
     *  that is only cancelled, with a spinner, until it is posted once more. */
    fun replied(context: Context, tag: String) {
        val manager = manager(context)
        val shown = manager.activeNotifications.firstOrNull { it.tag == tag }?.notification ?: return
        shown.flags = shown.flags or Notification.FLAG_ONLY_ALERT_ONCE
        manager.notify(tag, 1, shown)
        manager.cancel(tag, 1)
    }

    /** Sends an answer or a reply to the server. True when the bot has it. */
    fun answer(context: Context, what: Map<String, String>): Boolean {
        val url = prefs(context).getString("url", null) ?: return false
        val token = prefs(context).getString("token", null) ?: return false
        val connection = URL("$url/v1/answer").openConnection() as HttpURLConnection
        return try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 10_000
            connection.readTimeout = 40_000
            connection.doOutput = true
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "application/json")
            val body = JSONObject(what)
            connection.outputStream.use { it.write(body.toString().toByteArray()) }
            // 409: that prompt is no longer open. The chat says so.
            connection.responseCode == 200 || connection.responseCode == 409
        } catch (_: java.io.IOException) {
            false
        } finally {
            connection.disconnect()
        }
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
            "clear" -> Push.clear(this, session)
            else -> Push.show(this, kind, session, d["id"] ?: "", d["title"] ?: "", d["body"] ?: "")
        }
    }
}

/** Yes or No on a permission prompt's notification, or a reply typed on a message's. */
class AnswerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val session = intent.getStringExtra("session") ?: return
        val answer = intent.action ?: return
        if (answer == Push.REPLY) {
            val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(Push.REPLY)?.toString()?.trim() ?: ""
            Push.replied(context, "$session|")
            if (text.isEmpty()) return
            val pending = goAsync()
            thread {
                if (!Push.answer(context, mapOf("session" to session, "text" to text))) {
                    Push.show(context, "failed", session, "reply", "Your reply may not have been sent", text)
                }
                pending.finish()
            }
            return
        }
        val id = intent.getStringExtra("id") ?: return
        context.getSystemService(NotificationManager::class.java).cancel("$session|$id", 1)
        val pending = goAsync()
        thread {
            if (!Push.answer(context, mapOf("session" to session, "id" to id, "answer" to answer))) {
                Push.show(context, "failed", session, id, "Not answered", "The server could not be reached. Open the chat to answer.")
            }
            pending.finish()
        }
    }
}
