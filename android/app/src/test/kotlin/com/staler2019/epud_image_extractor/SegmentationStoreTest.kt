package com.staler2019.epud_image_extractor

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SegmentationStoreTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val dir get() = folder.root
    private val consentFile get() = File(dir, "segmentation-consent")

    private fun store(versionCode: Int = 10300) = SegmentationStore(dir, versionCode)

    @Test
    fun `there is no consent at first`() {
        assertFalse(store().hasConsent)
    }

    @Test
    fun `consent outlives the process`() {
        assertTrue(store().grantConsent())

        assertTrue(store().hasConsent)
    }

    @Test
    fun `consent to another notice does not count`() {
        consentFile.writeText("1.4.0-1")

        assertFalse(store().hasConsent)
    }

    @Test
    fun `half a notice version does not count`() {
        consentFile.writeText(SegmentationStore.NOTICE_VERSION.dropLast(1))

        assertFalse(store().hasConsent)
    }

    @Test
    fun `an unreadable consent does not count`() {
        consentFile.mkdir()

        assertFalse(store().hasConsent)
    }

    @Test
    fun `consent that cannot be saved is reported and does not count`() {
        val store = SegmentationStore(folder.newFile("not-a-folder"), 10300)

        assertFalse(store.grantConsent())
        assertFalse(store.hasConsent)
    }

    @Test
    fun `withdrawing ends the consent for good`() {
        val store = store()
        store.grantConsent()

        assertTrue(store.withdrawConsent())

        assertFalse(store.hasConsent)
        assertFalse(store().hasConsent)
    }

    @Test
    fun `withdrawing without consent succeeds`() {
        assertTrue(store().withdrawConsent())
    }

    @Test
    fun `a withdrawal that cannot be saved is reported and still holds`() {
        val store = store()
        store.grantConsent()
        dir.setWritable(false)
        try {
            assertFalse(store.withdrawConsent())
            assertTrue(consentFile.exists())
            assertFalse(store.hasConsent)
            assertTrue(store.isWithdrawalUnsaved)
        } finally {
            dir.setWritable(true)
        }
        assertTrue(store.withdrawConsent())
        assertFalse(store.isWithdrawalUnsaved)
    }

    @Test
    fun `only a failed withdrawal is unsaved`() {
        val store = store()
        assertFalse(store.isWithdrawalUnsaved)
        store.grantConsent()
        assertFalse(store.isWithdrawalUnsaved)
    }

    @Test
    fun `consent can be given again after a failed withdrawal`() {
        val store = store()
        store.grantConsent()
        dir.setWritable(false)
        store.withdrawConsent()
        dir.setWritable(true)

        assertTrue(store.grantConsent())

        assertTrue(store.hasConsent)
    }

    @Test
    fun `turning the GPU off around a withdrawal brings no consent back`() {
        val store = store()
        store.grantConsent()
        store.turnGpuOff()
        store.withdrawConsent()
        store.turnGpuOff()

        assertFalse(store.hasConsent)
        assertFalse(store().hasConsent)
    }

    @Test
    fun `the GPU stays off for this version of the app only`() {
        assertFalse(store().isGpuOff)

        store().turnGpuOff()

        assertTrue(store().isGpuOff)
        assertFalse(store(versionCode = 10301).isGpuOff)
    }

    @Test
    fun `the notice names the library version in use`() {
        val version = Regex("""com\.google\.mediapipe:tasks-vision:([\d.]+)""")
            .find(File("build.gradle.kts").readText())!!.groupValues[1]

        assertEquals(version, SegmentationStore.NOTICE_VERSION.substringBefore('-'))
    }

    @Test
    fun `nothing but the two files is left behind`() {
        val store = store()
        store.grantConsent()
        store.turnGpuOff()

        assertEquals(
            setOf("segmentation-consent", "segmentation-gpu-off"),
            dir.list()!!.toSet(),
        )
    }
}
