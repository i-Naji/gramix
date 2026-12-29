package sh.naji.gramix

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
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
