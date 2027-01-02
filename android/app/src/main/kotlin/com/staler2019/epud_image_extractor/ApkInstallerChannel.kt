package com.staler2019.epud_image_extractor

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * Installs the update the Dart side downloaded and verified.
 *
 * Only `<cacheDir>/updates/update.apk` is ever installed (the Dart side
 * passes no path). Before the PackageInstaller session is opened, the archive
 * must name this package and carry a higher versionCode than the installed
 * one; Android itself enforces the same-signer rule on commit.
 */
class ApkInstallerChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.staler2019.epud_image_extractor/apk_installer"
        private const val NOTIFICATION_PERMISSION_REQUEST = 4201

        @Volatile
        private var current: ApkInstallerChannel? = null

        /** Forwards an [InstallFailurePayload] to Dart (from [InstallStatusReceiver]). */
        fun reportFailure(payload: Map<String, Any?>) {
            val channel = current?.channel ?: return
            Handler(Looper.getMainLooper()).post {
                channel.invokeMethod("installFailed", payload)
            }
        }

        fun versionCodeOf(info: PackageInfo): Long =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }

        fun installedPackageInfo(context: Context): PackageInfo {
            val pm = context.packageManager
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, 0)
            }
        }
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
        current = this
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installedVersionName" -> result.success(installedPackageInfo(activity).versionName)
            "canRequestInstalls" -> result.success(activity.packageManager.canRequestPackageInstalls())
            "openInstallPermissionSettings" -> {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}"),
                    ),
                )
                result.success(null)
            }
            "requestNotificationPermission" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        NOTIFICATION_PERMISSION_REQUEST,
                    )
                }
                result.success(null)
            }
            "install" -> install(result)
            else -> result.notImplemented()
        }
    }

    private fun install(result: MethodChannel.Result) {
        val context = activity.applicationContext
        Thread {
            val failure = try {
                commitSession(context)
            } catch (e: Exception) {
                InstallFailurePayload.of(
                    PackageInstaller.STATUS_FAILURE,
                    "Install failed: ${e.message ?: e.javaClass.simpleName}",
                )
            }
            mainHandler.post {
                if (failure != null) channel.invokeMethod("installFailed", failure)
                result.success(null)
            }
        }.start()
    }

    /** Returns an [InstallFailurePayload], or null once the session is committed. */
    private fun commitSession(context: Context): Map<String, Any?>? {
        val updatesDir = File(context.cacheDir, "updates").canonicalFile
        val apk = File(updatesDir, "update.apk").canonicalFile
        if (apk.parentFile != updatesDir || !apk.isFile) {
            return InstallFailurePayload.of(PackageInstaller.STATUS_FAILURE, "Update file is missing")
        }

        val pm = context.packageManager
        val archive = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(apk.path, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(apk.path, 0)
        } ?: return InstallFailurePayload.of(
            PackageInstaller.STATUS_FAILURE_INVALID,
            "Update file is not a valid APK",
        )
        if (archive.packageName != context.packageName) {
            return InstallFailurePayload.of(PackageInstaller.STATUS_FAILURE_INVALID, "Update is for another app")
        }
        if (versionCodeOf(archive) <= versionCodeOf(installedPackageInfo(context))) {
            return InstallFailurePayload.of(
                PackageInstaller.STATUS_FAILURE_INVALID,
                "Update is not newer than the installed version",
            )
        }

        val installer = pm.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        ).apply {
            setAppPackageName(context.packageName)
            setSize(apk.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val sessionId = installer.createSession(params)
        installer.openSession(sessionId).use { session ->
            session.openWrite("update.apk", 0, apk.length()).use { out ->
                FileInputStream(apk).use { input -> input.copyTo(out) }
                session.fsync(out)
            }
            val statusIntent = Intent(context, InstallStatusReceiver::class.java)
            // The system fills in EXTRA_STATUS, so the PendingIntent must be mutable;
            // it stays explicit (targets our non-exported receiver only).
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val pending = PendingIntent.getBroadcast(context, sessionId, statusIntent, flags)
            session.commit(pending.intentSender)
        }
        return null
    }
}
