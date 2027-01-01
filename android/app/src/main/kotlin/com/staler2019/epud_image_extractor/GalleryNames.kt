package com.staler2019.epud_image_extractor

import java.io.File
import java.util.Locale

/**
 * The naming rules for pictures saved into `Pictures/EpubImageExtractor/<book>`.
 *
 * Names come from the EPUB, which anyone can write, so everything is checked
 * here again even though the Dart side already cleans the book name.
 */
object GalleryNames {
    private const val MAX_BYTES = 255

    /** The app's folder under the shared Pictures folder. */
    const val APP_FOLDER = "EpubImageExtractor"

    /** MediaStore's `RELATIVE_PATH` of [book]'s folder. */
    fun relativePath(book: String): String = "Pictures/$APP_FOLDER/$book/"

    /** Whether [file] resolves to somewhere below [root], links and `..` followed. */
    fun isInside(root: File, file: File): Boolean =
        file.canonicalPath.startsWith(root.canonicalPath + File.separator)

    private val mimes = mapOf(
        "png" to "image/png",
        "jpg" to "image/jpeg",
        "jpeg" to "image/jpeg",
        "gif" to "image/gif",
        "webp" to "image/webp",
        "bmp" to "image/bmp",
        "svg" to "image/svg+xml",
        "avif" to "image/avif",
        "jxl" to "image/jxl",
        "tif" to "image/tiff",
        "tiff" to "image/tiff",
    )

    /**
     * The name to write [name] under, given the names already in the folder.
     * Without [keepBoth] it is [name] itself, so the picture there is replaced;
     * with it, `base-2.ext`, `base-3.ext`… until one is free. Shared storage
     * ignores case, so this does too.
     */
    fun pick(ownNames: Set<String>, name: String, keepBoth: Boolean): String {
        if (!keepBoth) return name
        val taken = ownNames.mapTo(HashSet()) { it.lowercase(Locale.ROOT) }
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val extension = if (dot > 0) name.substring(dot) else ""
        var candidate = name
        var i = 2
        while (candidate.lowercase(Locale.ROOT) in taken) {
            candidate = "$base-$i$extension"
            i++
        }
        return candidate
    }

    private val refused = Regex("[\"*:<>?\\\\|\u0001-\u001F\u007F]")

    /**
     * [name] as shared storage keeps it: the characters it refuses become `_`,
     * as MediaStore itself does, so a name saved before is found again.
     * NUL is left for [validName] to refuse.
     */
    fun displayName(name: String): String = name.replace(refused, "_")

    /** A single, visible file name: no `/`, no NUL, not dot-leading, at most 255 bytes. */
    fun validName(name: String): Boolean =
        name.isNotEmpty() &&
            !name.startsWith('.') &&
            '/' !in name &&
            '\u0000' !in name &&
            name.toByteArray(Charsets.UTF_8).size <= MAX_BYTES

    /** The book folder follows the same rule as a file name. */
    fun validBook(book: String): Boolean = validName(book)

    /** The picture type of [name] by its extension, or null when it is not a picture. */
    fun imageMime(name: String): String? {
        val dot = name.lastIndexOf('.')
        if (dot <= 0) return null
        return mimes[name.substring(dot + 1).lowercase(Locale.ROOT)]
    }
}
