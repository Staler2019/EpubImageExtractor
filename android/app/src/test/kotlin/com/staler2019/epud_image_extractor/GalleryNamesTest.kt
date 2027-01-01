package com.staler2019.epud_image_extractor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class GalleryNamesTest {
    @Test
    fun `without keepBoth the name is reused, so Save All replaces`() {
        assertEquals("1.jpg", GalleryNames.pick(setOf("1.jpg"), "1.jpg", keepBoth = false))
    }

    @Test
    fun `with keepBoth a free name is kept as it is`() {
        assertEquals("a-cutout.png", GalleryNames.pick(setOf("b.png"), "a-cutout.png", keepBoth = true))
    }

    @Test
    fun `with keepBoth a taken name gets the next number`() {
        val own = setOf("a-cutout.png", "a-cutout-2.png")
        assertEquals("a-cutout-3.png", GalleryNames.pick(own, "a-cutout.png", keepBoth = true))
    }

    @Test
    fun `names are compared without case, as shared storage does`() {
        assertEquals("a-2.PNG", GalleryNames.pick(setOf("A.png"), "a.PNG", keepBoth = true))
    }

    @Test
    fun `a name without an extension is numbered at its end`() {
        assertEquals("a-2", GalleryNames.pick(setOf("a"), "a", keepBoth = true))
    }

    @Test
    fun `plain names are valid`() {
        for (name in listOf("1.jpg", "異世界.png", "Vol. 1.gif", "a-cutout-2.png")) {
            assertTrue(name, GalleryNames.validName(name))
        }
    }

    @Test
    fun `names that leave the folder, hide, or break are invalid`() {
        for (name in listOf("", ".", "..", ".nomedia", ".a.png", "a/b.png", "a\u0000.png", "a".repeat(252) + ".png")) {
            assertFalse(name, GalleryNames.validName(name))
        }
    }

    @Test
    fun `a book folder follows the same rule`() {
        assertTrue(GalleryNames.validBook("Book_app"))
        for (book in listOf("", ".", "..", ".hidden", "a/b")) {
            assertFalse(book, GalleryNames.validBook(book))
        }
    }

    @Test
    fun `picture types come from a fixed list`() {
        val expected = mapOf(
            "a.png" to "image/png",
            "a.JPG" to "image/jpeg",
            "a.jpeg" to "image/jpeg",
            "a.gif" to "image/gif",
            "a.webp" to "image/webp",
            "a.bmp" to "image/bmp",
            "a.svg" to "image/svg+xml",
            "a.avif" to "image/avif",
            "a.jxl" to "image/jxl",
            "a.tif" to "image/tiff",
            "a.tiff" to "image/tiff",
        )
        for ((name, mime) in expected) {
            assertEquals(name, mime, GalleryNames.imageMime(name))
        }
    }

    @Test
    fun `anything else has no picture type and is skipped`() {
        for (name in listOf("a.terminal", "a.html", "a", "a.png.exe", ".png")) {
            assertNull(name, GalleryNames.imageMime(name))
        }
    }

    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun `a file in the book folder stays inside the app folder`() {
        val root = File(folder.root, "EpubImageExtractor")
        assertTrue(GalleryNames.isInside(root, File(root, "Book/1.jpg")))
    }

    @Test
    fun `a path that climbs out, or is the root itself, is not inside`() {
        val root = File(folder.root, "EpubImageExtractor")
        assertFalse(GalleryNames.isInside(root, File(root, "../DCIM/1.jpg")))
        assertFalse(GalleryNames.isInside(root, File(folder.root, "EpubImageExtractor-x/1.jpg")))
        assertFalse(GalleryNames.isInside(root, root))
    }

    @Test
    fun `the relative path names the book folder under Pictures`() {
        assertEquals("Pictures/EpubImageExtractor/Book/", GalleryNames.relativePath("Book"))
    }

    // MediaStore stores these characters as `_`; matching on the raw name made
    // a second Save All add `a_b (1).png` instead of replacing (measured, API 33).
    @Test
    fun `characters shared storage refuses become underscores`() {
        assertEquals("a_b_c_d_e_f_g_.png", GalleryNames.displayName("a:b*c?d\"e<f>g|.png"))
        assertEquals("a_b.png", GalleryNames.displayName("a\u0001b.png"))
        assertEquals("a_b.png", GalleryNames.displayName("a\\b.png"))
    }

    @Test
    fun `ordinary names are left as they are`() {
        for (name in listOf("1.jpg", "異世界.png", "Vol. 1.gif", "a-cutout-2.png")) {
            assertEquals(name, GalleryNames.displayName(name))
        }
    }
}
