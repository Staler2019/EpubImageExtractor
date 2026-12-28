package com.staler2019.epud_image_extractor

import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * What the cutout remembers on this device: the consent to the notice, and
 * whether the GPU failed. [dir] must stay out of backups, so that consent does
 * not move to another device.
 *
 * One file each: writing one can never bring back an old value of the other,
 * and a withdrawal only deletes, which also works on a full disk.
 */
class SegmentationStore(dir: File, private val versionCode: Int) {
    private val consent = File(dir, "segmentation-consent")
    private val gpuOff = File(dir, "segmentation-gpu-off")

    /** Set once a withdrawal began, in case the file cannot be deleted. */
    private var withdrawn = false

    /** Whether the user agreed to the notice as it reads now. */
    val hasConsent: Boolean
        @Synchronized get() = !withdrawn && read(consent) == NOTICE_VERSION

    /** Returns whether the consent was saved; it does not count otherwise. */
    @Synchronized
    fun grantConsent(): Boolean {
        if (!write(consent, NOTICE_VERSION)) return false
        withdrawn = false
        return true
    }

    /**
     * Returns whether the withdrawal was saved. In this process it holds
     * either way.
     */
    @Synchronized
    fun withdrawConsent(): Boolean {
        withdrawn = true
        return consent.delete() || !consent.exists()
    }

    /** Whether the consent would come back with a restart, though withdrawn. */
    val isWithdrawalUnsaved: Boolean
        @Synchronized get() = withdrawn && consent.exists()

    /** Whether the GPU failed in this version of the app. */
    val isGpuOff: Boolean
        @Synchronized get() = read(gpuOff) == versionCode.toString()

    @Synchronized
    fun turnGpuOff() {
        // Not saved: the GPU is tried again after a restart, with a timeout.
        write(gpuOff, versionCode.toString())
    }

    private fun read(file: File): String? = try {
        file.readText()
    } catch (_: IOException) {
        null
    }

    private fun write(file: File, text: String): Boolean {
        val part = File(file.path + ".part")
        return try {
            FileOutputStream(part).use {
                it.write(text.toByteArray())
                it.fd.sync()
            }
            part.renameTo(file)
        } catch (_: IOException) {
            false
        }
    }

    companion object {
        /**
         * The notice shown before the first cutout: the MediaPipe version it
         * describes, then the revision of its text. A change of either asks
         * for consent again.
         */
        const val NOTICE_VERSION = "1.5.0-1"
    }
}
