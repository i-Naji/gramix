package sh.naji.gramix

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Paint
import android.media.MediaRouter2
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sh.naji.gramix/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> result.success(
                        show(Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String))),
                    )
                    "output" -> result.success(pickOutput())
                    "musicFolder" -> musicFolder(call.arguments == true, result)
                    "musicChanged" -> {
                        MediaScannerConnection.scanFile(
                            applicationContext, arrayOf(call.arguments as String), null, null,
                        )
                        result.success(true)
                    }
                    "openFolder" -> result.success(openFolder(call.arguments as String))
                    "missingLetters" -> thread {
                        val ranges = missingLetters()
                        runOnUiThread { result.success(ranges) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Whoever waits for the answer about the Music folder. */
    private var waiting: MethodChannel.Result? = null

    private val music
        get() = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC), "Gramix",
        )

    private fun musicFolder(ask: Boolean, result: MethodChannel.Result) {
        val may = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ||
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
        when {
            may -> result.success(music.path)
            !ask || waiting != null -> result.success(null)
            else -> {
                waiting = result
                requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), STORAGE)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode != STORAGE) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            return
        }
        val yes = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        waiting?.success(if (yes) music.path else null)
        waiting = null
    }

    private fun openFolder(path: String): Boolean {
        val inside = path.removePrefix(Environment.getExternalStorageDirectory().path + "/")
        val folder = DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents", "primary:$inside",
        )
        return show(
            Intent(Intent.ACTION_VIEW).setDataAndType(
                folder, DocumentsContract.Document.MIME_TYPE_DIR,
            ),
        )
    }

    /** The characters without a font, as sorted ranges. */
    private fun missingLetters(): List<Int> {
        val paint = Paint()
        val blocks = listOf(
            0x860..0x2fff, 0xa000..0xabff, 0xe000..0xf8ff, 0xfb00..0xffef,
            0x10000..0x16fff, 0x1cc00..0x1ceff, 0x1d000..0x1d7ff,
            0x1e000..0x1fbff,
        )
        // These have no shape of their own.
        val shapeless = setOf(
            Character.NON_SPACING_MARK, Character.ENCLOSING_MARK,
            Character.COMBINING_SPACING_MARK, Character.FORMAT, Character.CONTROL,
            Character.SPACE_SEPARATOR, Character.LINE_SEPARATOR,
            Character.PARAGRAPH_SEPARATOR,
        ).map { it.toInt() }
        val ranges = mutableListOf<Int>()
        for (code in blocks.flatten()) {
            if (Character.getType(code) in shapeless) continue
            if (paint.hasGlyph(String(Character.toChars(code)))) continue
            if (ranges.lastOrNull() == code - 1) {
                ranges[ranges.lastIndex] = code
            } else {
                ranges += listOf(code, code)
            }
        }
        return ranges
    }

    private fun pickOutput(): Boolean {
        if (Build.VERSION.SDK_INT >= 34 &&
            MediaRouter2.getInstance(this).showSystemOutputSwitcher()
        ) {
            return true
        }
        return show(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
    }

    private fun show(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    private companion object {
        const val STORAGE = 71
    }
}
