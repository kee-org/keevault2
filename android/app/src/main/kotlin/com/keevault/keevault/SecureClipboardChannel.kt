package com.keevault.keevault

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The `com.keevault.keevault/secure_clipboard` channel used by `KeeClipboard` (lib/kee_clipboard.dart).
 *
 * MainActivity and AutofillActivity each have their own engine, so both must register it. Without it,
 * `writeSensitive` falls back to a plain copy that Android does not treat as sensitive.
 */
object SecureClipboardChannel {
    private const val CHANNEL = "com.keevault.keevault/secure_clipboard"

    fun register(flutterEngine: FlutterEngine, context: Context) {
        val appContext = context.applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "copySensitive" -> {
                    val text = call.argument<String>("text")
                    if (text != null) {
                        // Tells Dart whether the system showed its own "Copied" confirmation
                        result.success(copySensitive(appContext, text))
                    } else {
                        result.error("INVALID_ARGUMENT", "Text cannot be null", null)
                    }
                }
                "clear" -> {
                    // Unlike setting an empty clip, removing it does not trigger Android 13+'s "Copied" overlay.
                    clipboard(appContext).clearPrimaryClip()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun clipboard(context: Context) = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    private fun copySensitive(context: Context, text: String): Boolean {
        val clip = ClipData.newPlainText("sensitive_data", text)
        val isAndroid13OrHigher = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        clip.description.extras = PersistableBundle().apply {
            // Below API 33 the constant does not exist, so use its literal value for backward compatibility
            putBoolean(
                if (isAndroid13OrHigher) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE",
                true,
            )
        }
        clipboard(context).setPrimaryClip(clip)
        // Android 13+ handles the UI feedback overlay natively
        return isAndroid13OrHigher
    }
}
