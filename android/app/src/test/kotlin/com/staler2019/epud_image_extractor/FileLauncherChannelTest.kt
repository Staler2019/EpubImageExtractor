package com.staler2019.epud_image_extractor

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FileLauncherChannelTest {
    @Test
    fun `a MediaStore picture may be opened`() {
        assertTrue(FileLauncherChannel.isMediaRef("content://media/external/images/media/7"))
        assertTrue(FileLauncherChannel.isMediaRef("content://media/external_primary/images/media/7"))
    }

    @Test
    fun `anything else is refused, so no grant goes to another provider`() {
        for (ref in listOf(
            "",
            "not a uri",
            "/storage/emulated/0/Pictures/a.png",
            "file:///storage/emulated/0/Pictures/a.png",
            "content://com.example.provider/a.png",
            "content://media.evil/images/7",
            "content://user@media/external/images/media/7",
            "content://media:1/external/images/media/7",
            "http://media/external/images/media/7",
            "content://media",
        )) {
            assertFalse(ref, FileLauncherChannel.isMediaRef(ref))
        }
    }
}
