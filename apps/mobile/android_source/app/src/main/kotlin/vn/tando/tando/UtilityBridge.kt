package vn.tando.tando

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** Bounded, user-selected CSV import and explicit customer contact actions. */
class UtilityBridge(private val activity: Activity, private val channel: MethodChannel) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var toast: Toast? = null

    @Suppress("DEPRECATION")
    fun bind() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "toast" -> {
                    val message = call.argument<String>("message")
                    if (message.isNullOrBlank() || message.length > 500) {
                        result.error("invalid_message", null, null)
                    } else {
                        toast?.cancel()
                        toast = Toast.makeText(activity.applicationContext, message, Toast.LENGTH_SHORT)
                        toast?.show()
                        result.success(null)
                    }
                }
                "contact" -> {
                    val phone = call.argument<String>("phone")
                    val kind = call.argument<String>("kind")
                    if (activity.packageName != "vn.tando.order" ||
                        phone == null || !Regex("^0[0-9]{9,10}$").matches(phone) ||
                        kind !in listOf("call", "zalo")) {
                        result.error("invalid_phone", null, null)
                    } else {
                        try {
                            val intent = if (kind == "call")
                                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", phone, null))
                            else Intent(Intent.ACTION_VIEW, Uri.parse("https://zalo.me/" + phone))
                            activity.startActivity(intent)
                            result.success(null)
                        } catch (_: Exception) { result.error("contact_unavailable", null, null) }
                    }
                }
                "pickPriceFile" -> {
                    if (activity.packageName != "vn.tando.sales" || pending != null) {
                        result.error("file_unavailable", null, null)
                        return@setMethodCallHandler
                    }
                    pending = result
                    try {
                        // CSV MIME types vary between document providers; only
                        // bounded UTF-8 data accepted by the strict Dart parser.
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        activity.startActivityForResult(intent, REQUEST)
                    } catch (_: Exception) { finish(null, "file_unavailable") }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun activityResult(code: Int, resultCode: Int, data: Intent?) {
        if (code != REQUEST || pending == null) return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { finish(null, null); return }
        if (uri.scheme != "content") { finish(null, "file_unavailable"); return }
        val current = pending
        try {
            executor.execute {
                val bytes = try {
                    activity.contentResolver.openInputStream(uri)?.use { input ->
                        val out = ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            if (n == 0) continue
                            require(out.size() + n <= 262144)
                            out.write(buffer, 0, n)
                        }
                        out.toByteArray()
                    }
                } catch (_: Exception) { null }
                main.post {
                    if (pending === current) finish(bytes, if (bytes == null) "file_unavailable" else null)
                }
            }
        } catch (_: Exception) { finish(null, "file_unavailable") }
    }

    private fun finish(bytes: ByteArray?, error: String?) {
        val result = pending ?: return
        pending = null
        if (error == null) result.success(bytes) else result.error(error, null, null)
    }

    fun unbind() {
        channel.setMethodCallHandler(null)
        finish(null, "file_cancelled")
        toast?.cancel()
        executor.shutdownNow()
    }

    companion object { private const val REQUEST = 8492 }
}
