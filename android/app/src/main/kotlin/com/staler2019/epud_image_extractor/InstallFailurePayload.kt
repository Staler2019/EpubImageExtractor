package com.staler2019.epud_image_extractor

import android.content.pm.PackageInstaller

/**
 * The `installFailed` argument sent to Dart, read by `ApkInstaller._onNativeCall`
 * (`lib/services/apk_installer.dart`), which turns [PackageInstaller] statuses into
 * "offer again next launch" or "never offer this version again".
 */
object InstallFailurePayload {
    fun of(status: Int, message: String): Map<String, Any?> =
        mapOf("status" to status, "message" to message)

    /** A PackageInstaller session result other than success or pending. */
    fun fromSessionResult(status: Int, message: String?): Map<String, Any?> =
        of(status, message ?: "Install failed (status $status)")

    /** The system asked for confirmation but sent no intent to show. */
    fun missingConfirmation(): Map<String, Any?> =
        of(PackageInstaller.STATUS_FAILURE, "Install needs confirmation but none was provided")
}
