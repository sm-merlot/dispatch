package app.client

import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Push.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Reader.CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "free") Reader.close { result.success(null) } else result.notImplemented()
        }
        Share.attach(flutterEngine.dartExecutor.binaryMessenger)
        Photos.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Video.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Update.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Lock.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        // While there is a call.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dispatch/call").setMethodCallHandler { call, result ->
            if (call.method != "awake") return@setMethodCallHandler result.notImplemented()
            if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            Update.inCall = call.arguments == true
            result.success(null)
        }
        // Not when Android brings back an activity whose tap was handled.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) Push.tapped(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Push.tapped(intent)
    }

    override fun onResume() {
        super.onResume()
        Push.active(this)
    }

    override fun onPause() {
        Push.inFront = false
        Update.left()
        super.onPause()
    }

    override fun onDestroy() {
        Push.detach(this)
        Update.detach(this)
        Share.detach()
        Lock.detach()
        super.onDestroy()
    }

    @Deprecated("Still how the phone answers")
    override fun onActivityResult(request: Int, code: Int, data: Intent?) {
        if (request == Update.REQUEST) return Update.answered(this)
        if (request == Lock.REQUEST) return Lock.answered(code == RESULT_OK)
        @Suppress("DEPRECATION")
        super.onActivityResult(request, code, data)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == Push.PERMISSION) Push.asked(this)
        if (code == Photos.PERMISSION) Photos.asked(this)
    }
}
