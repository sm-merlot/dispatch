package app.client

import android.content.Context
import android.content.Intent
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The invitation that opened the app, kept until the Dart side (sign_up.dart) takes it. */
object Links {
    private var channel: MethodChannel? = null
    private var waiting: String? = null

    fun attach(context: Context, messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "dispatch/links").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(waiting)
                    waiting = null
                } else {
                    result.notImplemented()
                }
            }
        }
        installed(context.applicationContext)
    }

    fun detach() {
        channel = null
    }

    fun opened(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        give(intent.dataString ?: return)
        intent.data = null
    }

    private fun give(link: String) {
        waiting = link
        channel?.invokeMethod("opened", null)
    }

    /** Google Play knows which link led to it. Asked once, at the first start. */
    private fun installed(context: Context) {
        val kept = context.getSharedPreferences("links", Context.MODE_PRIVATE)
        if (kept.getBoolean("asked", false)) return
        val play = InstallReferrerClient.newBuilder(context).build()
        try {
            play.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(code: Int) {
                    if (code == InstallReferrerClient.InstallReferrerResponse.SERVICE_UNAVAILABLE) return
                    kept.edit().putBoolean("asked", true).apply()
                    try {
                        if (code == InstallReferrerClient.InstallReferrerResponse.OK) {
                            play.installReferrer.installReferrer?.takeIf { it.startsWith("invite=") }?.let(::give)
                        }
                        play.endConnection()
                    } catch (_: Exception) {
                        // Then they tap the link again.
                    }
                }

                override fun onInstallReferrerServiceDisconnected() {}
            })
        } catch (_: Exception) {
            // A phone without Google Play.
        }
    }
}
