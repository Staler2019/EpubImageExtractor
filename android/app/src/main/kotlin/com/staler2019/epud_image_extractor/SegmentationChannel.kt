package com.staler2019.epud_image_extractor

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.system.ErrnoException
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The `segmentation` channel: finds the object at tapped points with MediaPipe,
 * on this device. Needs Android 9 and an arm64 processor.
 *
 * MediaPipe sends usage statistics to Google, so nothing of it runs before the
 * user agreed to the notice. The Dart side is `ConsentingSegmentationEngine`.
 */
class SegmentationChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL)

    /** Null where the cutout is not supported. */
    private val client = if (isSupported) sharedClient(activity.applicationContext) else null
    private val session = client?.openSession()

    init {
        channel.setMethodCallHandler(this)
    }

    /** Lets go of the picture; for when the Flutter engine goes. */
    fun dispose() {
        channel.setMethodCallHandler(null)
        session?.release()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "isSupported") {
            result.success(isSupported)
            return
        }
        if (client == null || session == null || !isSupported) {
            if (call.method == "consent") result.success("notNeeded") else result.notImplemented()
            return
        }
        when (call.method) {
            "load" -> load(session, call, result)
            "segment" -> segment(session, call, result)
            "release" -> {
                session.release()
                result.success(null)
            }
            "consent" -> result.success(
                when {
                    client.hasConsent -> "given"
                    client.isWithdrawalUnsaved -> "withdrawalUnsaved"
                    else -> "needed"
                },
            )
            "grantConsent" -> result.success(client.grantConsent())
            "withdrawConsent" -> client.withdrawConsent {
                result.success(mapOf("saved" to it.saved, "ended" to it.ended))
            }
            "openPrivacyPage" -> result.success(openPrivacyPage())
            else -> result.notImplemented()
        }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun load(
        session: SegmentationClient.Session,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        if (rgba == null || !SegmentationLimits.isPicture(width, height, rgba.size.toLong())) {
            result.error("BAD_PICTURE", "Invalid picture", null)
            return
        }
        val memory = try {
            SegmentationService.sharedMemoryOf(rgba)
        } catch (e: ErrnoException) {
            result.error("SEGMENTATION_FAILED", e.message, null)
            return
        }
        if (session.load(memory, width, height)) {
            result.success(null)
        } else {
            result.error("NO_CONSENT", "No consent", null)
        }
    }

    private fun segment(
        session: SegmentationClient.Session,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val points = call.argument<List<Map<String, Any?>>>("points")?.map {
            val x = it["x"] as? Double
            val y = it["y"] as? Double
            val include = it["include"] as? Boolean
            if (x == null || y == null || include == null) null
            else SegmentationPoint(x.toFloat(), y.toFloat(), include)
        }?.filterNotNullOrNull()
        if (points == null || !SegmentationLimits.arePoints(points)) {
            result.error("BAD_POINTS", "Invalid points", null)
            return
        }
        if (!SegmentationLimits.fit(points)) {
            result.error("TOO_MANY_POINTS", "Too many points", null)
            return
        }
        session.segment(points) {
            when (it) {
                is SegmentationAnswer.Found -> result.success(
                    mapOf(
                        "width" to it.mask.width,
                        "height" to it.mask.height,
                        "mask" to it.mask.values,
                    ),
                )
                is SegmentationAnswer.Failed -> result.error(it.code, it.reason, null)
            }
        }
    }

    /** Returns whether an app opened the page. */
    private fun openPrivacyPage(): Boolean = try {
        activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PRIVACY_PAGE)))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        const val CHANNEL = "com.staler2019.epud_image_extractor/segmentation"
        private const val PRIVACY_PAGE =
            "https://developers.google.com/edge/mediapipe/solutions/privacy"

        private val isSupported =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                "arm64-v8a" in Build.SUPPORTED_ABIS

        private var shared: SegmentationClient? = null

        /** One client for all activities: a withdrawal must reach them all. */
        @RequiresApi(Build.VERSION_CODES.P)
        private fun sharedClient(context: Context): SegmentationClient =
            shared ?: SegmentationClient(
                SegmentationStore(
                    context.noBackupFilesDir,
                    ApkInstallerChannel.versionCodeOf(
                        ApkInstallerChannel.installedPackageInfo(context),
                    ).toInt(),
                ),
                SegmentationProcess(context),
                MainThreadScheduler(),
            ).also { shared = it }

        private fun <T : Any> List<T?>.filterNotNullOrNull(): List<T>? =
            if (any { it == null }) null else filterNotNull()
    }
}
