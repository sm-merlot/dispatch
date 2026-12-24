package app.client

import android.app.Activity
import android.app.KeyguardManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Asks for the phone's own lock: finger, face, PIN. Talks to lib/ui/app_lock.dart. */
object Lock {
    const val REQUEST = 73
    private var asking: MethodChannel.Result? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        MethodChannel(messenger, "dispatch/lock").setMethodCallHandler { call, result ->
            when (call.method) {
                "able" -> result.success(keyguard.isDeviceSecure)
                "ask" -> {
                    @Suppress("DEPRECATION") // the replacement can't fall back to the PIN on older phones
                    val ask = keyguard.createConfirmDeviceCredentialIntent("Dispatch", null)
                    // Without a lock there is nothing to ask for.
                    if (ask == null) return@setMethodCallHandler result.success(true)
                    asking?.success(false)
                    asking = result
                    try {
                        @Suppress("DEPRECATION")
                        activity.startActivityForResult(ask, REQUEST)
                    } catch (_: Exception) {
                        answered(false)
                    }
                }
                // Among the recent apps, no picture of the chats.
                "hide" -> {
                    if (Build.VERSION.SDK_INT >= 33) activity.setRecentsScreenshotEnabled(call.arguments != true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun answered(yes: Boolean) {
        asking?.success(yes)
        asking = null
    }

    fun detach() = answered(false)
}
