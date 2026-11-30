package vn.tando.tando

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: NativeUpdater? = null
    private var authSession: AuthSession? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        authSession = AuthSession(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "vn.tando/auth_session"
        )).also { it.bind() }
        updater = NativeUpdater(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "vn.tando/app_update"
        )).also { it.bind() }
    }

    override fun onDestroy() {
        authSession?.unbind()
        authSession = null
        updater?.unbind()
        updater = null
        super.onDestroy()
    }
}
