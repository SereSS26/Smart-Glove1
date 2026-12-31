package ro.manusa.manusa_app

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * „Trimite către Mănușa” din alte aplicații (Notițe, WhatsApp, Keep, Galerie):
 * textul sau poza rețetei ajunge în aplicație pe canalul `ro.manusa/share`.
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private val reader = Executors.newSingleThreadExecutor()
    private val pending = ArrayDeque<Map<String, String>>()
    private var dartReady = false
    private val inboxDir get() = File(cacheDir, "shared-prescriptions")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ro.manusa/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        dartReady = true
                        result.success(pending.removeFirstOrNull())
                    }
                    "releaseImage" -> {
                        val path = call.arguments as? String
                        val file = path?.let { File(it) }
                        if (file?.parentFile == inboxDir) file.delete()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ro.manusa/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "openBluetooth" -> open(Settings.ACTION_BLUETOOTH_SETTINGS, result)
                "openLocation" -> open(Settings.ACTION_LOCATION_SOURCE_SETTINGS, result)
                "hideInRecents" -> {
                    if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        reader.execute {
            val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
            inboxDir.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        }
        receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    override fun onDestroy() {
        reader.shutdown()
        super.onDestroy()
    }

    private fun open(page: String, result: MethodChannel.Result) {
        try {
            startActivity(Intent(page))
            result.success(null)
        } catch (_: ActivityNotFoundException) {
            result.error("not_found", null, null)
        }
    }

    private fun receive(incoming: Intent?) {
        if (incoming?.action != Intent.ACTION_SEND) return
        reader.execute {
            val item = read(incoming) ?: return@execute
            runOnUiThread {
                if (isDestroyed) return@runOnUiThread
                if (dartReady) channel?.invokeMethod("shared", item) else pending.addLast(item)
            }
        }
    }

    private fun read(intent: Intent?): Map<String, String>? {
        if (intent?.action != Intent.ACTION_SEND) return null
        val type = intent.type ?: return null
        if (type.startsWith("text/")) {
            // O rețetă are câteva rânduri; un text uriaș ar bloca aplicația.
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.take(MAX_TEXT) ?: return null
            return mapOf("text" to text)
        }
        if (type.startsWith("image/")) {
            val uri: Uri = (if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }) ?: return null
            if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
            var temporary: File? = null
            return try {
                contentResolver.openInputStream(uri)?.use { input ->
                    inboxDir.mkdirs()
                    val file = File.createTempFile("reteta_", ".img", inboxDir)
                    temporary = file
                    file.outputStream().use { output ->
                        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                        var total = 0L
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            total += count
                            require(total <= MAX_IMAGE)
                            output.write(buffer, 0, count)
                        }
                    }
                    mapOf("image" to file.absolutePath)
                }
            } catch (_: Exception) {
                temporary?.delete()
                null
            }
        }
        return null
    }

    private companion object {
        const val MAX_TEXT = 20_000
        const val MAX_IMAGE = 32L * 1024 * 1024
    }
}
