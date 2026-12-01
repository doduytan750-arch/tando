package vn.tando.tando

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: NativeUpdater? = null
    private var authSession: AuthSession? = null
    private var deliveryLocation: DeliveryLocation? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        authSession = AuthSession(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "vn.tando/auth_session"
        )).also { it.bind() }
        if (packageName == "vn.tando.order") {
            deliveryLocation = DeliveryLocation(this, MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger, "vn.tando/delivery_location"
            )).also { it.bind() }
        }
        updater = NativeUpdater(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "vn.tando/app_update"
        )).also { it.bind() }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        deliveryLocation?.permissionsResult(requestCode)
    }

    override fun onStop() {
        deliveryLocation?.cancel()
        super.onStop()
    }

    override fun onDestroy() {
        deliveryLocation?.unbind()
        deliveryLocation = null
        authSession?.unbind()
        authSession = null
        updater?.unbind()
        updater = null
        super.onDestroy()
    }
}
