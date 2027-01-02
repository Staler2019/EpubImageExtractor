package com.staler2019.epud_image_extractor

import org.junit.Assert.assertEquals
import org.junit.Test

class InstallFailurePayloadTest {
    @Test
    fun `of carries the status and the message under the keys Dart reads`() {
        assertEquals(
            mapOf("status" to 4, "message" to "Update is for another app"),
            InstallFailurePayload.of(4, "Update is for another app"),
        )
    }

    @Test
    fun `a session result keeps the system status and message`() {
        assertEquals(
            mapOf("status" to 5, "message" to "INSTALL_FAILED_UPDATE_INCOMPATIBLE"),
            InstallFailurePayload.fromSessionResult(5, "INSTALL_FAILED_UPDATE_INCOMPATIBLE"),
        )
    }

    @Test
    fun `a session result without a message names the status`() {
        assertEquals(
            mapOf("status" to 3, "message" to "Install failed (status 3)"),
            InstallFailurePayload.fromSessionResult(3, null),
        )
    }

    @Test
    fun `a missing confirmation is a plain failure`() {
        assertEquals(
            mapOf("status" to 1, "message" to "Install needs confirmation but none was provided"),
            InstallFailurePayload.missingConfirmation(),
        )
    }
}
