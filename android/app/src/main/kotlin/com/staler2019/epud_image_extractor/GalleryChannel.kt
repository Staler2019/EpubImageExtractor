package com.staler2019.epud_image_extractor

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Saves pictures into the shared `Pictures/EpubImageExtractor/<book>/`, with
 * no folder picker.
 *
 * API 29+ writes through MediaStore, which needs no permission for the app's
 * own pictures. API 24–28 asks for `WRITE_EXTERNAL_STORAGE` once, writes the
 * file and has it indexed. Either way Dart gets back a `content://media/` URI,
 * never a path. Errors: `invalid` (a name or type this refuses), `busy` (a
 * permission prompt is already open), `permission_denied`, `failed`.
 */
class GalleryChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.staler2019.epud_image_extractor/gallery"
        private const val PERMISSION_REQUEST = 4202
    }

    private class Request(
        val book: String,
        val name: String,
        val mime: String,
        val bytes: ByteArray,
        val keepBoth: Boolean,
        val result: MethodChannel.Result,
    )

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var waitingForPermission: Request? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    fun dispose() {
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save") {
            result.notImplemented()
            return
        }
        val book = call.argument<String>("book")
        val name = call.argument<String>("name")?.let { GalleryNames.displayName(it) }
        val bytes = call.argument<ByteArray>("bytes")
        val keepBoth = call.argument<Boolean>("keepBoth") ?: false
        val mime = name?.let { GalleryNames.imageMime(it) }
        if (book == null || name == null || bytes == null || mime == null ||
            !GalleryNames.validBook(book) || !GalleryNames.validName(name)
        ) {
            result.error("invalid", "not a picture name this app saves", null)
            return
        }
        val request = Request(book, name, mime, bytes, keepBoth, result)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            run(request) { saveToMediaStore(it) }
        } else if (activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            saveToFile(request)
        } else if (waitingForPermission != null) {
            result.error("busy", "a permission prompt is already open", null)
        } else {
            waitingForPermission = request
            activity.requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                PERMISSION_REQUEST,
            )
        }
    }

    /** From the activity; true when the answer was to this channel's prompt. */
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val request = waitingForPermission ?: return true
        waitingForPermission = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            saveToFile(request)
        } else {
            request.result.error("permission_denied", "storage permission denied", null)
        }
        return true
    }

    private fun run(request: Request, save: (Request) -> Map<String, String>) {
        worker.execute {
            val answer = try {
                Result.success(save(request))
            } catch (e: Exception) {
                Result.failure(e)
            }
            main.post {
                answer.fold(
                    { request.result.success(it) },
                    { request.result.error("failed", it.message ?: it.javaClass.simpleName, null) },
                )
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToMediaStore(request: Request): Map<String, String> {
        val resolver = activity.contentResolver
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val relativePath = GalleryNames.relativePath(request.book)

        // Without a read permission only the app's own rows come back.
        val own = HashMap<String, Long>()
        resolver.query(
            collection,
            arrayOf(MediaStore.Images.Media._ID, MediaStore.Images.Media.DISPLAY_NAME),
            "${MediaStore.Images.Media.RELATIVE_PATH} = ?",
            arrayOf(relativePath),
            null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                own[cursor.getString(1)] = cursor.getLong(0)
            }
        }

        val target = GalleryNames.pick(own.keys, request.name, request.keepBoth)
        val existing = own.entries.firstOrNull { it.key.equals(target, ignoreCase = true) }
        val uri: Uri
        if (existing != null) {
            uri = ContentUris.withAppendedId(collection, existing.value)
            // "wt" truncates, so a smaller picture leaves no old bytes behind.
            resolver.openOutputStream(uri, "wt")?.use { it.write(request.bytes) }
                ?: error("cannot write $target")
        } else {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, target)
                put(MediaStore.Images.Media.MIME_TYPE, request.mime)
                put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            uri = resolver.insert(collection, values) ?: error("cannot add $target")
            try {
                resolver.openOutputStream(uri)?.use { it.write(request.bytes) }
                    ?: error("cannot write $target")
                resolver.update(
                    uri,
                    ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) },
                    null,
                    null,
                )
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        }
        // MediaStore may have renamed it, when another app owns that name.
        val written = resolver.query(
            uri,
            arrayOf(MediaStore.Images.Media.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { if (it.moveToFirst()) it.getString(0) else null } ?: target
        return mapOf("ref" to uri.toString(), "name" to written)
    }

    @Suppress("DEPRECATION")
    private fun saveToFile(request: Request) {
        val pictures = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
        val root = File(pictures, GalleryNames.APP_FOLDER)
        val dir = File(root, request.book)
        worker.execute {
            val file = try {
                if (!GalleryNames.isInside(root, dir)) error("outside the app folder")
                if (!dir.isDirectory && !dir.mkdirs()) error("cannot create ${dir.name}")
                val names = dir.list()?.toSet() ?: emptySet()
                val target = File(dir, GalleryNames.pick(names, request.name, request.keepBoth))
                if (!GalleryNames.isInside(dir, target)) error("outside the book folder")
                FileOutputStream(target).use { it.write(request.bytes) }
                target
            } catch (e: Exception) {
                main.post { request.result.error("failed", e.message ?: e.javaClass.simpleName, null) }
                return@execute
            }
            MediaScannerConnection.scanFile(
                activity.applicationContext,
                arrayOf(file.path),
                arrayOf(request.mime),
            ) { _, uri ->
                main.post {
                    if (uri == null) {
                        request.result.error("failed", "not indexed", null)
                    } else {
                        request.result.success(mapOf("ref" to uri.toString(), "name" to file.name))
                    }
                }
            }
        }
    }
}
