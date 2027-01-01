package com.staler2019.epud_image_extractor

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.URI
import java.net.URISyntaxException

/**
 * Opens a picture the app saved, in the system's image viewer.
 *
 * url_launcher's `ACTION_VIEW` carries no read grant, and Google Photos
 * refuses a MediaStore picture without one (measured on API 33), so this
 * sends the picture with its type and `FLAG_GRANT_READ_URI_PERMISSION`. Only
 * a `content://media/` URI is ever sent, so no grant goes to another
 * provider's data. Folders stay on url_launcher: they need no grant.
 */
class FileLauncherChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.staler2019.epud_image_extractor/file_launcher"

        /** Whether [ref] is a MediaStore URI: scheme `content`, authority exactly `media`. */
        fun isMediaRef(ref: String): Boolean {
            val uri = try {
                URI(ref)
            } catch (_: URISyntaxException) {
                return false
            }
            return uri.scheme == "content" &&
                uri.rawAuthority == "media" &&
                !uri.rawPath.isNullOrEmpty()
        }
    }

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> result.success(open(call.argument<String>("ref")))
            else -> result.notImplemented()
        }
    }

    private fun open(ref: String?): Boolean {
        if (ref == null || !isMediaRef(ref)) return false
        val uri = Uri.parse(ref)
        val type = activity.contentResolver.getType(uri) ?: "image/*"
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, type)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return try {
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
