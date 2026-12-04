package vn.tando.tando

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.os.SystemClock
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID

class OrderExportProvider : FileProvider()

/** Native Unicode layout with line wrapping; no data leaves the device until
 * Android's explicit share chooser. The export cache is not the updater cache. */
object OrderExport {
    private const val TTL = 24L * 60 * 60 * 1000
    private const val MAX_FILE = 24L * 1024 * 1024
    private const val MAX_BITMAP_HEIGHT = 16000
    private const val MAX_PAGES = 100

    fun allowedFormat(packageName: String, format: String?): Boolean =
        when (packageName) {
            "vn.tando.sales" -> format == "png" || format == "pdf"
            "vn.tando.order" -> format == "png"
            else -> false
        }

    private fun layout(text: String, width: Int, size: Float): StaticLayout {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = size
            typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        }
        return StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setIncludePad(true)
            .setLineSpacing(size * .20f, 1f)
            .build()
    }

    // Persist elapsed realtime (milliseconds since boot, including sleep),
    // not the adjustable wall clock. If the current uptime is smaller, or
    // a legacy/corrupt marker cannot establish age, start a new grace window.
    // Even across an undetected reboot, now - saved >= TTL proves that the
    // current boot alone has lasted at least TTL. Never infer receipt from
    // chooser dismissal. App/OS eviction may still remove cache independently.
    private fun recordAge(dir: File, elapsed: Long) {
        try { File(dir, ".elapsed").writeText(elapsed.toString()) }
        catch (_: Exception) { /* No marker means a new conservative window on prune. */ }
    }

    @Synchronized
    fun pruneExpired(cache: File, now: Long = SystemClock.elapsedRealtime()) {
        val root = File(cache, "tando_exports")
        for (dir in root.listFiles()?.filter { it.isDirectory }.orEmpty()) {
            val saved = try { File(dir, ".elapsed").readText().toLongOrNull() }
                catch (_: Exception) { null }
            if (saved == null || saved < 0L || saved > now) {
                recordAge(dir, now)
            } else if (now - saved >= TTL) {
                dir.deleteRecursively()
            }
        }
    }

    @Synchronized
    fun create(cache: File, text: String, format: String): File {
        require(text.isNotBlank() && text.length <= 65536 && format in listOf("png", "pdf"))
        val root = File(cache, "tando_exports")
        require(root.isDirectory || root.mkdirs())
        pruneExpired(cache)
        // Bound private-cache growth without deleting recently shared files.
        val retained = root.listFiles()?.filter { it.isDirectory }.orEmpty()
        require(retained.size < 32 && retained.sumOf { folder -> folder.listFiles()?.sumOf { it.length() } ?: 0L } < 128L * 1024 * 1024)
        val dir = File(root, UUID.randomUUID().toString())
        require(dir.mkdir())
        val file = File(dir, "don-hang.$format")
        try {
            if (format == "png") png(file, text) else pdf(file, text)
            require(file.length() in 1..MAX_FILE)
            // Retention starts after rendering, not before it.
            recordAge(dir, SystemClock.elapsedRealtime())
            return file
        } catch (e: Throwable) {
            dir.deleteRecursively()
            throw e
        }
    }

    private fun png(file: File, text: String) {
        val width = 720
        val margin = 24
        val body = layout(text, width - 2 * margin, 23f)
        val height = body.height + 2 * margin
        require(height in 1..MAX_BITMAP_HEIGHT)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            canvas.translate(margin.toFloat(), margin.toFloat())
            body.draw(canvas)
            file.outputStream().use { require(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        } finally { bitmap.recycle() }
    }

    // A4 pages at 72 dpi. Break only at actual wrapped line boundaries.
    // Drawing each slice of the same layout preserves Vietnamese diacritics.
    private fun pdf(file: File, text: String) {
        val width = 595
        val height = 842
        val margin = 30
        val footer = 24
        val available = height - 2 * margin - footer
        val body = layout(text, width - 2 * margin, 12f)
        val document = PdfDocument()
        try {
            var start = 0
            var pageNumber = 0
            val footPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.DKGRAY
                textSize = 10f
            }
            while (start < body.lineCount) {
                val top = body.getLineTop(start)
                var end = start
                while (end < body.lineCount && body.getLineBottom(end) - top <= available) end++
                require(end > start && ++pageNumber <= MAX_PAGES)
                val page = document.startPage(PdfDocument.PageInfo.Builder(width, height, pageNumber).create())
                val canvas = page.canvas
                canvas.drawColor(Color.WHITE)
                canvas.save()
                canvas.clipRect(margin, margin, width - margin, margin + body.getLineBottom(end - 1) - top)
                canvas.translate(margin.toFloat(), (margin - top).toFloat())
                body.draw(canvas)
                canvas.restore()
                canvas.drawText("Tân Đô · Trang $pageNumber", margin.toFloat(), (height - margin).toFloat(), footPaint)
                document.finishPage(page)
                start = end
            }
            file.outputStream().use { document.writeTo(it) }
        } finally { document.close() }
    }
}
