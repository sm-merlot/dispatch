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
    private const val UNSENT = "unsent"

    /** What a notification and its buttons keep of the push. */
    val ABOUT = listOf("kind", "session", "id", "title", "account", "shared")

    private var activity: Activity? = null
    private var channel: MethodChannel? = null
    private var waiting: MethodChannel.Result? = null

    /** Dart is listening. A tap that came before waits. */
    private var started = false
    private var tap: Map<String, String>? = null

    @Volatile var inFront = false
    @Volatile private var showing: Pair<String, String>? = null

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
                        val account = call.argument<String>("account") ?: ""
                        showing = call.argument<String>("session")?.let { account to it }
                        if (inFront) showing?.let { clear(activity, it.first, it.second) }
                        result.success(null)
                    }
                    "unsent" -> {
                        val accounts = call.argument<List<String>>("accounts") ?: emptyList()
                        if (accounts.isEmpty()) Unsent.over(activity)
                        else Unsent.later(activity, accounts, call.argument<String>("account") ?: "", call.argument<String>("session") ?: "")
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
        val about = mapOf("kind" to kind, "session" to (intent.getStringExtra("session") ?: ""), "account" to (intent.getStringExtra("account") ?: ""))
        if (started) channel?.invokeMethod("tapped", about) else tap = about
    }

    /** The app is in front. Notifications stay until their chat is opened. */
    fun active(context: Context) {
        inFront = true
        showing?.let { clear(context, it.first, it.second) }
    }

    private fun allowed(context: Context) = manager(context).areNotificationsEnabled()

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    /** What the tags of a chat's notifications begin with. The account is empty when the server didn't say. */
    private fun chat(account: String, session: String) = if (account.isEmpty()) "$session|" else "$account $session|"

    /** Those of a chat, or with an empty [session] the alerts'. */
    fun clear(context: Context, account: String, session: String) {
        val manager = manager(context)
        for (n in manager.activeNotifications) {
            val tag = n.tag ?: continue
            if (tag.startsWith(chat(account, session)) || tag.startsWith(chat("", session))) manager.cancel(tag, n.id)
        }
    }

    /** [about]: kind, session, id, title and account of the push. */
    fun show(context: Context, about: Map<String, String>, body: String) {
        val kind = about["kind"] ?: return
        val session = about["session"] ?: ""
        val id = about["id"] ?: ""
        val title = about["title"] ?: ""
        val account = about["account"] ?: ""
        if (inFront && session.isNotEmpty() && session == showing?.second && (account.isEmpty() || account == showing?.first)) return
        val manager = manager(context)
        // A session's messages share one notification. A prompt has its own.
        val chat = kind == "message" || kind == "person"
        val tag = chat(account, session) + if (chat) "" else id
        val builder = builder(context, manager, about, tag, body)
        if (chat) {
            stack(context, manager, tag, title, body, id, builder)
            actions(context, about, tag, builder)
        }
        manager.notify(tag, 1, builder.build())
    }

    /**
     * Now with what the message says, without a sound. Not when its notification
     * is gone: the chat was read, or the user swiped it away. Not on the main
     * thread: Android needs a moment to list one that is new.
     */
    fun reword(context: Context, about: Map<String, String>, body: String) {
        val id = about["id"] ?: ""
        if (id.isEmpty()) return
        val tag = chat(about["account"] ?: "", about["session"] ?: "")
        val manager = manager(context)
        for (wait in listOf(0L, 100L, 300L, 600L)) {
            Thread.sleep(wait)
            val there = manager.activeNotifications.firstOrNull { it.tag == tag }?.notification?.extras?.getStringArrayList("ids") ?: continue
            if (id !in there) continue
            val builder = builder(context, manager, about, tag, body).setOnlyAlertOnce(true)
            stack(context, manager, tag, about["title"] ?: "", body, id, builder)
            actions(context, about, tag, builder)
            manager.notify(tag, 1, builder.build())
            return
        }
    }

    private fun builder(context: Context, manager: NotificationManager, about: Map<String, String>, tag: String, body: String): Notification.Builder {
        val kind = about["kind"] ?: ""
        val session = about["session"] ?: ""
        val into = if (kind == "alert") ALERTS else if (session.contains("@")) PEOPLE else SESSIONS
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannels(
                listOf(
                    NotificationChannel(SESSIONS, Words.tr(context, "Agents"), NotificationManager.IMPORTANCE_HIGH),
                    NotificationChannel(PEOPLE, Words.tr(context, "People"), NotificationManager.IMPORTANCE_HIGH),
                    NotificationChannel(ALERTS, Words.tr(context, "Alerts"), NotificationManager.IMPORTANCE_HIGH),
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
            .putExtra("kind", kind).putExtra("session", session).putExtra("account", about["account"])
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        // With several accounts: whose it is.
        if (about["shared"] == "true") builder.setSubText(about["account"])
        return builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(about["title"])
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(if (kind == "alert") Notification.CATEGORY_STATUS else Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
    }

    private fun actions(context: Context, about: Map<String, String>, tag: String, builder: Notification.Builder) {
        fun intent(what: String, flags: Int) = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, AnswerReceiver::class.java).setAction(what).setData(Uri.fromParts("dispatch", tag, null))
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                .apply { for (key in ABOUT) putExtra(key, about[key]) },
            flags or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Android fills in what was typed.
        val typed = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val reply = Notification.Action.Builder(null, Words.tr(context, "Reply"), intent("reply", typed))
            .addRemoteInput(RemoteInput.Builder("text").setLabel(Words.tr(context, "Message")).build())
        val read = Notification.Action.Builder(null, Words.tr(context, "Mark as read"), intent("read", PendingIntent.FLAG_IMMUTABLE))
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

    /** In place of a chat's notification: what became of the answer typed there. With [unsent] it goes away once that is sent. */
    fun note(context: Context, about: Map<String, String>, words: String, unsent: Boolean = false) {
        val manager = manager(context)
        val tag = chat(about["account"] ?: "", about["session"] ?: "")
        val builder = builder(context, manager, about, tag, words).setOnlyAlertOnce(true)
        if (unsent) builder.addExtras(Bundle().apply { putBoolean(UNSENT, true) })
        manager.notify(tag, 1, builder.build())
    }

    /** Something was written in the app, and could not be sent after it was closed: Unsent.kt. */
    fun unsent(context: Context, about: Map<String, String>, failed: Boolean) {
        val manager = manager(context)
        // As in lib/tailnet.dart.
        val words = if ((about["account"] ?: "").endsWith(".ts.net")) "Connect Tailscale and open Dispatch to send your message." else "Open Dispatch to send your message."
        val told = about + mapOf("kind" to UNSENT, "title" to Words.tr(context, if (failed) "Not sent" else "Not sent yet"))
        val builder = builder(context, manager, told, UNSENT, Words.tr(context, words))
        manager.notify(UNSENT, 1, builder.setOnlyAlertOnce(true).addExtras(Bundle().apply { putBoolean(UNSENT, true) }).build())
    }

    /** Takes those two away. */
    fun sent(context: Context) {
        val manager = manager(context)
        for (n in manager.activeNotifications) if (n.notification.extras.getBoolean(UNSENT)) manager.cancel(n.tag, n.id)
    }

    /** Adds a message to those the session's notification already shows, or changes the one with that [id]. */
    private fun stack(context: Context, manager: NotificationManager, tag: String, title: String, body: String, id: String, builder: Notification.Builder) {
        val old = manager.activeNotifications.firstOrNull { it.tag == tag }?.notification?.extras
        val texts = ArrayList(old?.getStringArrayList("texts") ?: arrayListOf())
        val ids = ArrayList(old?.getStringArrayList("ids") ?: texts.map { "" })
        var times = old?.getLongArray("times") ?: longArrayOf()
        var count = old?.getInt("count") ?: 0
        val known = if (id.isEmpty()) -1 else ids.indexOf(id)
        if (known >= 0) {
            texts[known] = body
        } else {
            texts.add(body)
            ids.add(id)
            times += System.currentTimeMillis()
            count++
        }
        val from = maxOf(0, texts.size - 8) // more would not be shown
        val shown = ArrayList(texts.subList(from, texts.size))
        val at = times.copyOfRange(from, times.size)
        val style = if (Build.VERSION.SDK_INT >= 28) {
            val session = Person.Builder().setName(title).build()
            Notification.MessagingStyle(Person.Builder().setName(Words.tr(context, "You")).build()).also {
                shown.forEachIndexed { i, text -> it.addMessage(text, at[i], session) }
            }
        } else {
            @Suppress("DEPRECATION")
            Notification.MessagingStyle(Words.tr(context, "You")).also {
                shown.forEachIndexed { i, text -> it.addMessage(text, at[i], title) }
            }
        }
        builder.setStyle(style).setNumber(count).setShowWhen(true).setWhen(at.last())
            .addExtras(Bundle().apply {
                putStringArrayList("texts", shown)
                putStringArrayList("ids", ArrayList(ids.subList(from, ids.size)))
                putLongArray("times", at)
                putInt("count", count)
            })
    }
}

/** The buttons on a chat's notification. */
class AnswerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val what = intent.action ?: return
        val about = Push.ABOUT.associateWith { intent.getStringExtra(it) ?: "" }
        val session = about.getValue("session")
        val account = about.getValue("account")
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence("text")?.toString()?.trim() ?: ""
        if (what == "reply" && text.isEmpty()) return Push.clear(context, account, session)
        // Android gives this about ten seconds.
        val pending = goAsync()
        var over = false
        val done = { result: String? ->
            if (!over) {
                over = true
                when {
                    what == "read" || result == "sent" -> Push.clear(context, account, session)
                    result == "failed" -> Push.note(context, about, Words.tr(context, "Could not be sent: %s", text))
                    result == "waiting" -> {
                        Push.note(context, about, Words.tr(context, "Not sent yet. Dispatch keeps trying."), unsent = true)
                        Unsent.later(context, listOf(account), account, session)
                    }
                    else -> Push.note(context, about, Words.tr(context, "Open Dispatch to check that this was sent: %s", text))
                }
                pending.finish()
            }
        }
        try {
            Push.chats(context, what, about + ("text" to text), done)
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
        val account = d["account"] ?: ""
        when (val kind = d["kind"]) {
            null -> return
            // With the id of a call: only that is over.
            "clear" -> (d["id"] ?: "").let { if (Ring.ends(it)) Ring.ended(this, it) else Push.clear(this, account, session) }
            else -> {
                val id = d["id"] ?: ""
                if (kind == "person" && Ring.ends(id)) Ring.ended(this, id)
                if (kind == "person" && muted(account, session)) {
                    // A muted group is only heard when a message names the user.
                    if (id.isEmpty() || Ring.starts(id) || Ring.missed(id) || !quietGroup(account, session) || ask("named", account, session, id) != "yes") return
                }
                if (kind == "person" && Ring.starts(id)) return Ring.start(this, d, id)
                val body = d["body"] ?: ""
                // All the server can say of an encrypted one.
                Push.show(this, d, if (kind == "person" && Ring.missed(id)) Words.tr(this, "📞 Missed call") else if (body in Words.fromServer) Words.tr(this, body) else body)
                // Only then what it says: Android may end the app before that is here.
                if (kind == "person" && body == "New message" && wanted()) ask("text", account, session, id)?.let { Push.reword(this, d, it) }
            }
        }
    }

    private fun settings() = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    /** Noted by lib/push/muted.dart. */
    private fun muted(account: String, session: String) = try {
        val all = JSONObject(settings().getString("flutter.muted_chats", null) ?: "{}")
        // From before there were several accounts, or from a server that doesn't say which.
        val chats = all.optJSONObject(account) ?: all.keys().asSequence().firstNotNullOfOrNull { all.optJSONObject(it) }?.takeIf { account.isEmpty() } ?: all
        chats.optLong(session) > System.currentTimeMillis()
    } catch (_: JSONException) {
        false
    }

    /** Noted there too. */
    private fun quietGroup(account: String, session: String) = try {
        JSONObject(settings().getString("flutter.muted_groups", null) ?: "{}").optJSONArray(account)?.let { all -> (0 until all.length()).any { all.optString(it) == session } } ?: false
    } catch (_: JSONException) {
        false
    }

    /** The switch in the app's settings: lib/push/reader.dart. */
    private fun wanted() = settings().getBoolean("flutter.push_texts", false)

    /** Not on the main thread. Android gives this about ten seconds. */
    private fun ask(what: String, account: String, session: String, id: String): String? {
        val answered = CountDownLatch(1)
        val text = AtomicReference<String?>()
        Handler(Looper.getMainLooper()).post {
            try {
                Push.chats(this, what, mapOf("account" to account, "session" to session, "id" to id)) {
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
