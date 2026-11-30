package vn.tando.tando

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: NativeUpdater? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updater = NativeUpdater(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "vn.tando/app_update"
        )).also { it.bind() }
    }

    override fun onDestroy() {
        updater?.unbind()
        updater = null
        super.onDestroy()
    }
}
