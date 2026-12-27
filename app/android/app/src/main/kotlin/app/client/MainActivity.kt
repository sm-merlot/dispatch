package app.client

import android.content.Intent
import android.content.res.Configuration
import android.hardware.input.InputManager
import android.os.Bundle
import android.os.Handler
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.flame_engine.gamepads_android.GamepadsCompatibleActivity

class MainActivity : FlutterActivity(), GamepadsCompatibleActivity {
    // What controllers do goes to the gamepads plugin first.
    private var padKeys: ((KeyEvent) -> Boolean)? = null
    private var padSticks: ((MotionEvent) -> Boolean)? = null

    override fun registerInputDeviceListener(listener: InputManager.InputDeviceListener, handler: Handler?) =
        getSystemService(InputManager::class.java).registerInputDeviceListener(listener, handler)

    override fun registerKeyEventHandler(handler: (KeyEvent) -> Boolean) {
        padKeys = handler
    }

    override fun registerMotionEventHandler(handler: (MotionEvent) -> Boolean) {
        padSticks = handler
    }

    override fun dispatchKeyEvent(event: KeyEvent) = padKeys?.invoke(event) == true || super.dispatchKeyEvent(event)

    override fun dispatchGenericMotionEvent(event: MotionEvent) = padSticks?.invoke(event) == true || super.dispatchGenericMotionEvent(event)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Push.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Reader.CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "free") Reader.close { result.success(null) } else result.notImplemented()
        }
        Share.attach(flutterEngine.dartExecutor.binaryMessenger)
        Links.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Photos.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Video.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Cutout.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Update.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Lock.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        Sounds.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Ring.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        // Not when Android brings back an activity whose tap was handled.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            Push.tapped(intent)
            Links.opened(intent)
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0 && Ring.opened(this, intent)) setIntent(Intent())
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Links.opened(intent)
        if (!Ring.opened(this, intent)) Push.tapped(intent)
    }

    override fun onResume() {
        super.onResume()
        Push.active(this)
        Ring.resumed(this)
    }

    override fun onPause() {
        Push.inFront = false
        Update.left()
        super.onPause()
    }

    override fun onPictureInPictureModeChanged(on: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(on, config)
        Ring.floating(on)
    }

    override fun onDestroy() {
        Push.detach(this)
        Ring.detach(this)
        Update.detach(this)
        Share.detach()
        Links.detach()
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
