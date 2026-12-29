package com.staler2019.epud_image_extractor

import android.content.Context
import android.graphics.Bitmap
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.ByteBufferExtractor
import com.google.mediapipe.tasks.components.containers.NormalizedKeypoint
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.interactivesegmenter.InteractiveSegmenter
import com.google.mediapipe.tasks.vision.interactivesegmenter.InteractiveSegmenterOptions
import com.google.mediapipe.tasks.vision.interactivesegmenter.Stroke
import java.nio.ByteBuffer
import kotlin.math.roundToInt

/** A place on the picture, from 0 to 1 with y from the top. */
data class SegmentationPoint(val x: Float, val y: Float, val include: Boolean) {
    companion object {
        /** [points] as x, y and 1 for include or 0, one after the other. */
        fun pack(points: List<SegmentationPoint>): FloatArray =
            points.flatMap { listOf(it.x, it.y, if (it.include) 1f else 0f) }.toFloatArray()

        /** What [pack] made, or null when [packed] is something else. */
        fun unpack(packed: FloatArray?): List<SegmentationPoint>? {
            if (packed == null || packed.size % 3 != 0) return null
            return List(packed.size / 3) {
                SegmentationPoint(packed[it * 3], packed[it * 3 + 1], packed[it * 3 + 2] == 1f)
            }
        }
    }
}

/** What the Dart side may ask for. */
object SegmentationLimits {
    private const val MAX_SIDE = 2048

    /** The model took 512 without getting slower; this only bounds a request. */
    private const val MAX_POINTS = 256

    fun isPicture(width: Int, height: Int, bytes: Long): Boolean =
        width in 1..MAX_SIDE && height in 1..MAX_SIDE && bytes == width * height * 4L

    /** Whether each point lies on the picture and one is included. */
    fun arePoints(points: List<SegmentationPoint>): Boolean =
        // `in` is false for NaN and the infinities.
        points.all { it.x in 0f..1f && it.y in 0f..1f } && points.any { it.include }

    /** Whether there are not too many [points] for one request. */
    fun fit(points: List<SegmentationPoint>): Boolean = points.size <= MAX_POINTS
}

/** Names a picture: the session it belongs to, and which one of that session. */
data class PictureKey(val session: Int, val picture: Int)

/** How sure the model is of each pixel, 0 to 1. */
class SoftMask(val width: Int, val height: Int, val values: FloatArray)

/** How sure the model is of each pixel, 0 to 255. */
class ByteMask(val width: Int, val height: Int, val values: ByteArray)

/** The points are for another picture than the loaded one. */
class WrongPictureException : IllegalStateException("Another picture is loaded")

/** A model with one picture at a time. */
interface SegmentationModel : AutoCloseable {
    fun load(width: Int, height: Int, rgba: ByteBuffer)

    fun segment(points: List<SegmentationPoint>): SoftMask

    override fun close()
}

/** Finds the object at points of the loaded picture. For one thread. */
class Segmenter(private val createModel: (gpu: Boolean) -> SegmentationModel) {
    private var model: SegmentationModel? = null
    private var onGpu = false
    private var loaded: PictureKey? = null

    fun load(key: PictureKey, gpu: Boolean, width: Int, height: Int, rgba: ByteBuffer) {
        loaded = null
        if (onGpu != gpu) close()
        val model = model ?: createModel(gpu).also {
            model = it
            onGpu = gpu
        }
        model.load(width, height, rgba)
        loaded = key
    }

    fun segment(key: PictureKey, points: List<SegmentationPoint>): ByteMask {
        val model = model
        if (model == null || loaded != key) throw WrongPictureException()
        val found = model.segment(points)
        val values = found.values
        if (points.any { !it.include }) {
            // The model follows an excluded point only loosely: ask for the
            // excluded object as well, and take away what it claims more.
            val other = model.segment(points.map { it.copy(include = !it.include) }).values
            for (i in values.indices) {
                if (other[i] > CLAIM) {
                    values[i] *= 1 - ((other[i] - values[i]) / CLAIM_RAMP).coerceIn(0f, 1f)
                }
            }
        }
        return ByteMask(
            found.width,
            found.height,
            ByteArray(values.size) {
                val v = values[it]
                if (v.isNaN()) 0 else (v.coerceIn(0f, 1f) * 255).roundToInt().toByte()
            },
        )
    }

    fun close() {
        model?.close()
        model = null
    }

    private companion object {
        /** From here on the excluded object counts at all. */
        const val CLAIM = 0.2f

        /** By this much more, it takes the pixel wholly. */
        const val CLAIM_RAMP = 0.15f
    }
}

/** MediaPipe's interactive segmenter, on the GPU or the CPU. */
class MediaPipeModel(context: Context, gpu: Boolean) : SegmentationModel {
    private val segmenter = InteractiveSegmenter.createFromOptions(
        context,
        InteractiveSegmenterOptions.builder()
            .setBaseOptions(
                BaseOptions.builder()
                    .setModelAssetPath("interactive_segmentation.task")
                    .setDelegate(if (gpu) Delegate.GPU else Delegate.CPU)
                    .build(),
            )
            .build(),
    )

    override fun load(width: Int, height: Int, rgba: ByteBuffer) {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.setHasAlpha(false)
        bitmap.copyPixelsFromBuffer(rgba)
        segmenter.setImage(BitmapImageBuilder(bitmap).build())
    }

    override fun segment(points: List<SegmentationPoint>): SoftMask {
        val strokes = points.map {
            Stroke.builder()
                .setBrushMode(
                    if (it.include) Stroke.BrushMode.POSITIVE else Stroke.BrushMode.NEGATIVE,
                )
                .setPoints(listOf(NormalizedKeypoint.create(it.x, it.y)))
                .setCompleted(true)
                .build()
        }
        return segmenter.segment(strokes).use { mask ->
            val values = FloatArray(mask.width * mask.height)
            ByteBufferExtractor.extract(mask).asFloatBuffer().get(values)
            SoftMask(mask.width, mask.height, values)
        }
    }

    override fun close() = segmenter.close()
}
