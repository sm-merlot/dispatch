package app.client

import android.app.Activity
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Rational
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Rings for a call while the app isn't in front, and shows the app over the
 * lock screen for it. Talks to lib/calls/system.dart, on the main thread but
 * for [start] and [stop].
 *
 * Over the lock screen nothing but the call may be seen: until Dart says that
 * the call covers the app, and again before it goes, a [curtain] does.
 */
object Ring {
    private const val CHANNEL = "calls"
    private const val ONGOING = "call"
    const val TAG = "ring"
    private const val START = "call-"
    private const val END = "callend-"

    /** As long as the other side calls, and a bit. */
    private const val PATIENCE = 65_000L

    private val main = Handler(Looper.getMainLooper())
    private var activity: Activity? = null
    private var channel: MethodChannel? = null

    /** The call the app was opened for, until Dart takes it. */
    private var waiting: Map<String, Any>? = null
    private var curtain: TextView? = null
    private var near: PowerManager.WakeLock? = null
    private val giveUp = Runnable { activity?.let(::leave) }

    /** The id of the message says so: lib/chat/client.dart. */
    fun starts(id: String) = id.startsWith(START)
    fun ends(id: String) = id.startsWith(END)
    fun missed(id: String) = id.startsWith("${END}missed-")

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        this.activity = activity
        channel = MethodChannel(messenger, "dispatch/call").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        result.success(waiting)
                        waiting = null
                    }
                    // The app rings by itself now.
                    "ringing" -> {
                        stop(activity)
                        result.success(null)
                    }
                    "covered" -> {
                        main.removeCallbacks(giveUp)
                        uncover()
                        result.success(null)
                    }
                    "awake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
                        // Until it is over, also with the screen off.
                        if (call.arguments == true) Update.inCall = true
                        result.success(null)
                    }
                    "talking" -> {
                        talking(activity, call.arguments as? String)
                        result.success(null)
                    }
                    "shows" -> shows(activity, call.arguments == true) { result.success(it) }
                    "near" -> {
                        near(activity, call.arguments == true)
                        result.success(null)
                    }
                    "watches" -> {
                        watch(activity, call.arguments == true)
                        result.success(null)
                    }
                    "floats" -> {
                        floats(activity, call.arguments == true)
                        result.success(null)
                    }
                    "over" -> {
                        stop(activity)
                        leave(activity)
                        result.success(null)
                    }
                    // Whether a call may open the app on a locked phone.
                    "allowed" -> result.success(Build.VERSION.SDK_INT < 34 || manager(activity).canUseFullScreenIntent())
                    "allow" -> {
                        if (Build.VERSION.SDK_INT >= 34) {
                            activity.startActivity(
                                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.fromParts("package", activity.packageName, null)),
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach(activity: Activity) {
        if (this.activity !== activity) return
        talking(activity, null)
        near(activity, false)
        watch(activity, false)
        main.removeCallbacks(giveUp)
        this.activity = null
        channel = null
        curtain = null
        waiting = null
    }

    private var watcher: ConnectivityManager.NetworkCallback? = null

    /** Tells whether data costs on the network in use, now and when that changes. */
    private fun watch(context: Context, on: Boolean) {
        val networks = context.applicationContext.getSystemService(ConnectivityManager::class.java)
        watcher?.let(networks::unregisterNetworkCallback)
        watcher = null
        if (!on) return
        val watcher = object : ConnectivityManager.NetworkCallback() {
            private var said: Boolean? = null

            override fun onCapabilitiesChanged(network: Network, can: NetworkCapabilities) {
                val metered = !can.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                main.post {
                    if (Ring.watcher !== this || said == metered) return@post
                    said = metered
                    channel?.invokeMethod("metered", metered)
                }
            }
        }
        // Android has a limit for these: a call goes on without.
        runCatching { networks.registerDefaultNetworkCallback(watcher) }.onSuccess { this.watcher = watcher }
    }

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)
    private fun locked(context: Context) = context.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    // ------------------------------------------------------- the notification

    /** [about]: the push. */
    fun start(context: Context, about: Map<String, String>, id: String) {
        // Then the app rings.
        if (Push.inFront) return
        val manager = manager(context)
        val session = about["session"] ?: ""
        val title = about["title"] ?: ""
        val open = open(context, "open", about, id)
        val answer = open(context, "answer", about, id)
        val decline = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, DeclineReceiver::class.java).setData(Uri.fromParts("dispatch", id, null))
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND).putExtra("session", session).putExtra("account", about["account"]).putExtra("id", id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val usage = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        val pattern = longArrayOf(0, 1000, 1000)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, Words.tr(context, "Calls"), NotificationManager.IMPORTANCE_HIGH).apply {
                    setSound(sound, usage)
                    enableVibration(true)
                    vibrationPattern = pattern
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                },
            )
            Notification.Builder(context, CHANNEL).setTimeoutAfter(PATIENCE)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_MAX).setSound(sound, usage).setVibrate(pattern)
        }
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(Words.tr(context, "Incoming call"))
            // With several accounts: which one.
            .setSubText(about["account"].takeIf { about["shared"] == "true" })
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .addExtras(android.os.Bundle().apply { putString("call", id.removePrefix(START)) })
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setStyle(Notification.CallStyle.forIncomingCall(Person.Builder().setName(title).setImportant(true).build(), decline, answer))
        } else {
            builder.addAction(Notification.Action.Builder(null, Words.tr(context, "Decline"), decline).build())
                .addAction(Notification.Action.Builder(null, Words.tr(context, "Answer"), answer).build())
        }
        // Over and over, until it is taken away.
        val ring = builder.build().apply { flags = flags or Notification.FLAG_INSISTENT }
        manager.notify(TAG, 1, ring)
        // Android 7 has no timeout of its own.
        if (Build.VERSION.SDK_INT < 26) main.postDelayed({ stop(context, id.removePrefix(START)) }, PATIENCE)
    }

    private fun open(context: Context, how: String, about: Map<String, String>, id: String) = PendingIntent.getActivity(
        context, 0,
        Intent(context, MainActivity::class.java).setAction("call.$how").setData(Uri.fromParts("dispatch", id, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("call", id.removePrefix(START)).putExtra("session", about["session"]).putExtra("title", about["title"]).putExtra("account", about["account"]),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** Of any call, or only of [call]. */
    fun stop(context: Context, call: String? = null) {
        val manager = manager(context)
        val now = manager.activeNotifications.firstOrNull { it.tag == TAG } ?: return
        if (call == null || now.notification.extras.getString("call") == call) manager.cancel(TAG, 1)
    }

    /** The call that a message with this [id] ends. */
    fun ended(context: Context, id: String) {
        val now = manager(context).activeNotifications.firstOrNull { it.tag == TAG }?.notification?.extras?.getString("call") ?: return
        if (id.contains(now)) stop(context, now)
    }

    // ----------------------------------------------------- opened for a call

    /** True when [intent] is about a call. */
    fun opened(activity: Activity, intent: Intent): Boolean {
        val how = intent.action?.takeIf { it.startsWith("call.") }?.removePrefix("call.") ?: return false
        val call = mapOf(
            "id" to (intent.getStringExtra("call") ?: return true),
            "chat" to (intent.getStringExtra("session") ?: return true),
            "account" to (intent.getStringExtra("account") ?: ""),
            "answer" to (how == "answer"),
            "locked" to locked(activity),
        )
        if (locked(activity)) {
            cover(activity, intent.getStringExtra("title") ?: "")
            over(activity, true)
            main.removeCallbacks(giveUp)
            main.postDelayed(giveUp, 30_000)
        }
        waiting = call
        channel?.invokeMethod("opened", null)
        return true
    }

    private fun over(activity: Activity, on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            activity.setShowWhenLocked(on)
            activity.setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) activity.window.addFlags(flags) else activity.window.clearFlags(flags)
        }
    }

    private fun cover(activity: Activity, words: String) {
        uncover()
        curtain = TextView(activity).apply {
            text = words
            textSize = 24f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setBackgroundColor(Color.BLACK)
            isClickable = true
            activity.addContentView(this, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        }
    }

    private fun uncover() {
        curtain?.let { (it.parent as? ViewGroup)?.removeView(it) }
        curtain = null
    }

    /** The call is over: a locked phone shows its lock screen again. */
    private fun leave(activity: Activity) {
        main.removeCallbacks(giveUp)
        if (locked(activity)) {
            cover(activity, "")
            over(activity, false)
            activity.moveTaskToBack(true)
        } else {
            over(activity, false)
            uncover()
            // The small window goes.
            if (Build.VERSION.SDK_INT >= 26 && activity.isInPictureInPictureMode) activity.moveTaskToBack(true)
        }
    }

    /** The app comes in front, which behind the lock screen it can't. */
    fun resumed(activity: Activity) {
        if (waiting == null && !locked(activity)) uncover()
    }

    // ----------------------------------------------------------- while talking

    /** Lets the microphone go on when the app isn't in front. Null: no more. */
    private fun talking(context: Context, with: String?) {
        Update.inCall = with != null
        val service = Intent(context, CallService::class.java).putExtra("with", with)
        if (with == null) {
            context.stopService(service)
        } else {
            try {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service) else context.startService(service)
            } catch (_: IllegalStateException) {
                // Not from the background. The call goes on while the app is in front.
            }
        }
    }

    /** Android shows the screen only for a service that says it does, and only after the user agreed. */
    private fun shows(context: Context, on: Boolean, done: (Boolean) -> Unit) {
        // Over already, or not talking.
        if (!Update.inCall) return done(!on)
        val service = Intent(context, CallService::class.java).putExtra("shows", on)
        CallService.shown = done
        try {
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service) else context.startService(service)
        } catch (_: IllegalStateException) {
            CallService.shown = null
            done(false)
        }
    }

    /** With the phone at the ear, the screen goes off. */
    private fun near(context: Context, on: Boolean) {
        val power = context.getSystemService(PowerManager::class.java)
        if (on && near == null && power.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
            near = power.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "dispatch:call").apply { acquire(4 * 60 * 60 * 1000L) }
        } else if (!on) {
            near?.takeIf { it.isHeld }?.release()
            near = null
        }
    }

    /** Whether the app becomes a small window over other apps when the user leaves it. */
    private fun floats(activity: Activity, on: Boolean) {
        // Before Android 12 the app has to do it itself, and also would for a question about a permission.
        if (Build.VERSION.SDK_INT < 31) return
        val hangUp = PendingIntent.getBroadcast(activity, 2, Intent(activity, HangUpReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)
        val icon = Icon.createWithResource(activity, android.R.drawable.ic_menu_close_clear_cancel)
        try {
            activity.setPictureInPictureParams(
                PictureInPictureParams.Builder()
                    .setAutoEnterEnabled(on)
                    .setAspectRatio(Rational(9, 16))
                    .setActions(listOf(RemoteAction(icon, Words.tr(activity, "Hang up"), Words.tr(activity, "Hang up"), hangUp)))
                    .build(),
            )
        } catch (_: IllegalStateException) {
            // This device has no small windows.
        }
    }

    fun floating(on: Boolean) {
        channel?.invokeMethod("floating", on)
    }

    fun hangUp() {
        channel?.invokeMethod("hangUp", null)
    }

    fun ongoing(context: Context, with: String): Notification {
        val open = PendingIntent.getActivity(
            context, 1,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager(context).createNotificationChannel(NotificationChannel(ONGOING, Words.tr(context, "Call in progress"), NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(context, ONGOING)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder.setSmallIcon(R.drawable.ic_notification).setContentTitle(with).setContentText(Words.tr(context, "On a call"))
            .setCategory(Notification.CATEGORY_CALL).setOngoing(true).setContentIntent(open).build()
    }
}

/** "Decline" on the notification. */
class DeclineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val session = intent.getStringExtra("session") ?: return
        val id = intent.getStringExtra("id") ?: return
        Ring.stop(context)
        // Android gives this about ten seconds.
        val pending = goAsync()
        var over = false
        val done = {
            if (!over) {
                over = true
                pending.finish()
            }
        }
        try {
            Push.chats(context, "decline", mapOf("account" to (intent.getStringExtra("account") ?: ""), "session" to session, "id" to id)) { done() }
        } catch (_: Exception) {
            done()
        }
        Handler(Looper.getMainLooper()).postDelayed(done, 9_000)
    }
}

/** "Hang up" on the small window. */
class HangUpReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Ring.hangUp()
}

class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.getStringExtra("with")?.let { with = it }
        val notification = Ring.ongoing(this, with)
        var ok = true
        if (Build.VERSION.SDK_INT >= 30) {
            val microphone = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            val shows = intent?.getBooleanExtra("shows", false) == true
            try {
                startForeground(2, notification, if (shows) microphone or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else microphone)
            } catch (_: SecurityException) {
                ok = false
                startForeground(2, notification, microphone)
            }
        } else {
            startForeground(2, notification)
        }
        shown?.invoke(ok)
        shown = null
        return START_NOT_STICKY
    }

    companion object {
        /** Whom the call is with. */
        private var with = "Dispatch"

        /** Told whether the screen may be shown now. */
        var shown: ((Boolean) -> Unit)? = null
    }
}
