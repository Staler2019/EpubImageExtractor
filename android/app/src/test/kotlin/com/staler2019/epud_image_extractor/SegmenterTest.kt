package com.staler2019.epud_image_extractor

import java.nio.ByteBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SegmenterTest {
    private val model = FakeModel()
    private val made = mutableListOf<Boolean>()
    private val segmenter = Segmenter { gpu ->
        made += gpu
        model
    }

    private val key = PictureKey(session = 1, picture = 1)
    private val hair = SegmentationPoint(0.25f, 0.5f, include = true)
    private val face = SegmentationPoint(0.5f, 0.5f, include = true)
    private val desk = SegmentationPoint(0.75f, 0.5f, include = false)

    private fun load(key: PictureKey = this.key, gpu: Boolean = true) =
        segmenter.load(key, gpu, 2, 1, ByteBuffer.allocate(8))

    private fun values(vararg v: Int) = ByteArray(v.size) { v[it].toByte() }

    @Test
    fun `included points alone take one run`() {
        load()
        model.answers += floatArrayOf(0f, 0.5f, 1f)

        val mask = segmenter.segment(key, listOf(hair, face))

        assertEquals(listOf(listOf(hair, face)), model.asked)
        assertArrayEquals(values(0, 128, 255), mask.values)
        assertEquals(3, mask.width)
        assertEquals(1, mask.height)
    }

    @Test
    fun `an excluded point adds a run with every point turned around`() {
        load()
        model.answers += floatArrayOf(1f)
        model.answers += floatArrayOf(0f)

        segmenter.segment(key, listOf(hair, desk))

        assertEquals(
            listOf(
                listOf(hair, desk),
                listOf(hair.copy(include = false), desk.copy(include = true)),
            ),
            model.asked,
        )
    }

    @Test
    fun `what the excluded object claims more strongly is taken away`() {
        load()
        //                          kept  ramp half  gone  weak claim
        model.answers += floatArrayOf(0.8f, 0.4f, 0.4f, 0.0f, 0.1f)
        model.answers += floatArrayOf(0.7f, 0.475f, 0.55f, 0.9f, 0.2f)

        val mask = segmenter.segment(key, listOf(hair, desk))

        assertArrayEquals(values(204, 51, 0, 0, 26), mask.values)
    }

    @Test
    fun `values outside 0 to 1 are clamped and NaN counts as nothing`() {
        load()
        model.answers += floatArrayOf(-1f, 2f, Float.NaN)

        assertArrayEquals(values(0, 255, 0), segmenter.segment(key, listOf(hair)).values)
    }

    @Test
    fun `points of another picture are refused`() {
        load()

        for (other in listOf(PictureKey(1, 2), PictureKey(2, 1))) {
            assertThrows(WrongPictureException::class.java) {
                segmenter.segment(other, listOf(hair))
            }
        }
        assertTrue(model.asked.isEmpty())
    }

    @Test
    fun `without a picture points are refused`() {
        assertThrows(WrongPictureException::class.java) {
            segmenter.segment(key, listOf(hair))
        }
    }

    @Test
    fun `a picture that failed to load leaves none`() {
        load()
        model.failLoad = true
        assertThrows(IllegalStateException::class.java) { load(PictureKey(1, 2)) }

        for (k in listOf(key, PictureKey(1, 2))) {
            assertThrows(WrongPictureException::class.java) {
                segmenter.segment(k, listOf(hair))
            }
        }
    }

    @Test
    fun `one model serves many pictures`() {
        load()
        load(PictureKey(1, 2))

        assertEquals(listOf(true), made)
        assertEquals(2, model.loaded)
        assertFalse(model.closed)
    }

    @Test
    fun `the other processor needs another model`() {
        load(gpu = true)
        load(gpu = false)

        assertEquals(listOf(true, false), made)
        assertTrue(model.closed)
    }

    @Test
    fun `closing ends the model and the picture`() {
        load()

        segmenter.close()

        assertTrue(model.closed)
        assertThrows(WrongPictureException::class.java) {
            segmenter.segment(key, listOf(hair))
        }
        load()
        assertEquals(listOf(true, true), made)
    }

    @Test
    fun `a picture has 1 to 2048 pixels a side and four bytes each`() {
        assertTrue(SegmentationLimits.isPicture(1, 1, 4))
        assertTrue(SegmentationLimits.isPicture(2048, 2048, 16_777_216))
        assertFalse(SegmentationLimits.isPicture(0, 1, 0))
        assertFalse(SegmentationLimits.isPicture(1, 0, 0))
        assertFalse(SegmentationLimits.isPicture(2049, 1, 8196))
        assertFalse(SegmentationLimits.isPicture(1, 2049, 8196))
        assertFalse(SegmentationLimits.isPicture(2, 2, 15))
        assertFalse(SegmentationLimits.isPicture(-2, -2, 16))
        // 65536 * 65536 * 4 is 0 in 32 bits.
        assertFalse(SegmentationLimits.isPicture(65536, 65536, 0))
    }

    @Test
    fun `points lie on the picture and one is included`() {
        fun at(x: Float, y: Float) = listOf(SegmentationPoint(x, y, true))

        assertTrue(SegmentationLimits.arePoints(at(0f, 1f)))
        assertTrue(SegmentationLimits.arePoints(List(257) { hair }))
        assertFalse(SegmentationLimits.arePoints(emptyList()))
        assertFalse(SegmentationLimits.arePoints(listOf(desk)))
        assertTrue(SegmentationLimits.arePoints(listOf(desk, hair)))
        for (bad in listOf(-0.01f, 1.01f, Float.NaN, Float.POSITIVE_INFINITY)) {
            assertFalse(SegmentationLimits.arePoints(at(bad, 0f)))
            assertFalse(SegmentationLimits.arePoints(at(0f, bad)))
        }
    }

    @Test
    fun `256 points fit and one more does not`() {
        assertTrue(SegmentationLimits.fit(List(256) { hair }))
        assertFalse(SegmentationLimits.fit(List(257) { hair }))
    }

    @Test
    fun `points survive the way to the other process`() {
        val points = listOf(hair, desk)

        assertEquals(points, SegmentationPoint.unpack(SegmentationPoint.pack(points)))
        assertNull(SegmentationPoint.unpack(floatArrayOf(0f, 0f)))
        assertNull(SegmentationPoint.unpack(null))
    }

    private class FakeModel : SegmentationModel {
        val asked = mutableListOf<List<SegmentationPoint>>()
        val answers = ArrayDeque<FloatArray>()
        var loaded = 0
        var closed = false
        var failLoad = false

        override fun load(width: Int, height: Int, rgba: ByteBuffer) {
            check(!failLoad)
            loaded++
        }

        override fun segment(points: List<SegmentationPoint>): SoftMask {
            asked += points
            val values = answers.removeFirst()
            return SoftMask(values.size, 1, values)
        }

        override fun close() {
            closed = true
        }
    }
}
