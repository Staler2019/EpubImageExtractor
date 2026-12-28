package com.staler2019.epud_image_extractor

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SegmentationClientTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val clock = FakeScheduler()
    private val connector = FakeConnector()
    private lateinit var store: SegmentationStore
    private lateinit var client: SegmentationClient

    private val points = listOf(SegmentationPoint(0.5f, 0.5f, include = true))
    private val more = points + SegmentationPoint(0.1f, 0.1f, include = false)

    @Before
    fun setUp() {
        store = SegmentationStore(folder.root, 10300)
        store.grantConsent()
        client = SegmentationClient(store, connector, clock)
    }

    /** One viewer: its session, its pictures and its answers. */
    private inner class Viewer {
        val session = client.openSession()
        val answers = mutableListOf<String>()

        fun load(): FakeMemory = FakeMemory().also {
            assertTrue(session.load(it, 4, 3))
        }

        fun segment(points: List<SegmentationPoint> = this@SegmentationClientTest.points) =
            session.segment(points) {
                answers += when (it) {
                    is SegmentationAnswer.Found -> "mask ${it.mask.width}"
                    is SegmentationAnswer.Failed -> it.code
                }
            }
    }

    private val process get() = connector.connections.last()

    /** Answers everything asked until nothing is under way. */
    private fun FakeConnection.answerAll() {
        ready()
        while (open.isNotEmpty()) done()
    }

    // ---- the plain way ----

    @Test
    fun `no process starts before there are points`() {
        val a = Viewer()
        a.load()

        assertTrue(connector.connections.isEmpty())
    }

    @Test
    fun `the picture goes first, then the points`() {
        val a = Viewer()
        a.load()
        a.segment()
        assertEquals(emptyList<String>(), process.sent)

        process.ready()
        assertEquals(listOf("load 1/1 gpu"), process.sent)
        process.done()
        assertEquals(listOf("load 1/1 gpu", "segment 1/1 1"), process.sent)
        process.done(mask = 7)

        assertEquals(listOf("mask 7"), a.answers)
    }

    @Test
    fun `further points use the picture already there`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.segment(more)
        process.done()

        assertEquals(listOf("load 1/1 gpu", "segment 1/1 1", "segment 1/1 2"), process.sent)
        assertEquals(2, a.answers.size)
        assertEquals(1, connector.connections.size)
    }

    @Test
    fun `points without a picture fail`() {
        val a = Viewer()
        a.segment()

        assertEquals(listOf("NO_PICTURE"), a.answers)
        assertTrue(connector.connections.isEmpty())
    }

    @Test
    fun `a service that cannot be bound fails`() {
        connector.refuse = true
        val a = Viewer()
        a.load()
        a.segment()
        a.segment()

        assertEquals(listOf("SEGMENTATION_FAILED", "SEGMENTATION_FAILED"), a.answers)
    }

    @Test
    fun `a refused bind also answers those waiting, and leaves nothing to close`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        b.load()
        a.segment()
        process.ready()
        b.segment()
        clock.advance(8_000)
        connector.refuse = true
        process.die()
        assertEquals(listOf("SEGMENTATION_FAILED"), a.answers)
        assertEquals(listOf("SEGMENTATION_FAILED"), b.answers)

        connector.refuse = false
        a.session.release()
        b.session.release()
        clock.advance(60_000)
        assertEquals(1, connector.connections.size)
    }

    // ---- consent ----

    @Test
    fun `without consent nothing starts`() {
        store.withdrawConsent()
        val a = Viewer()
        val memory = FakeMemory()

        assertFalse(a.session.load(memory, 4, 3))
        a.segment()

        assertTrue(memory.closed)
        assertEquals(listOf("NO_CONSENT"), a.answers)
        assertTrue(connector.connections.isEmpty())
    }

    @Test
    fun `a process left over is ended at the start without consent`() {
        assertEquals(0, connector.leftoversEnded)
        store.withdrawConsent()

        SegmentationClient(store, connector, clock)

        assertEquals(1, connector.leftoversEnded)
    }

    @Test
    fun `withdrawing ends the process and answers all, without closing or retrying`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        b.load()
        a.segment()
        process.ready()
        b.segment()
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }

        assertEquals(listOf("load 1/1 gpu", "kill"), process.sent)
        assertEquals(listOf("NO_CONSENT"), a.answers)
        assertEquals(listOf("NO_CONSENT"), b.answers)
        assertFalse(store.hasConsent)
        assertEquals(emptyList<Withdrawal>(), results)

        process.die()
        assertEquals(listOf(Withdrawal(saved = true, ended = true)), results)
        clock.advance(120_000)
        assertEquals(1, connector.connections.size)
        assertEquals(listOf("load 1/1 gpu", "kill"), process.sent)
        assertFalse(store.isGpuOff)
        assertEquals(1, results.size)
    }

    @Test
    fun `withdrawing while the service connects sends nothing afterwards`() {
        val a = Viewer()
        a.load()
        a.segment()
        val connecting = process

        client.withdrawConsent {}
        connecting.ready()

        assertEquals(listOf("kill"), connecting.sent)
        assertEquals(listOf("NO_CONSENT"), a.answers)
    }

    @Test
    fun `a process still starting is ended once it is there, and only then reported`() {
        val a = Viewer()
        a.load()
        a.segment()
        val starting = process
        var withdrawal: Withdrawal? = null

        client.withdrawConsent { withdrawal = it }

        assertEquals(emptyList<String>(), starting.sent)
        assertEquals(null, withdrawal)
        starting.ready()
        assertEquals(listOf("kill"), starting.sent)
        assertEquals(null, withdrawal)
        starting.die()
        assertEquals(Withdrawal(saved = true, ended = true), withdrawal)
    }

    @Test
    fun `a starting process is ended once, by its own connection`() {
        val a = Viewer()
        a.load()
        a.segment()
        val starting = process
        connector.holdsLeftovers = true
        var withdrawal: Withdrawal? = null

        client.withdrawConsent { withdrawal = it }
        starting.ready()
        // Killed while bound, it would be started again by the system.
        assertEquals(0, connector.leftoversEnded)

        starting.die()
        assertEquals(1, connector.leftoversEnded)
        assertEquals(null, withdrawal)
        connector.tellLeftovers(false)
        assertEquals(Withdrawal(saved = true, ended = false), withdrawal)
    }

    @Test
    fun `withdrawing while a starting process is given up leaves it to its connection`() {
        val a = Viewer()
        a.load()
        a.segment()
        val starting = process
        clock.advance(8_000)
        var withdrawal: Withdrawal? = null

        client.withdrawConsent { withdrawal = it }
        assertEquals(0, connector.leftoversEnded)
        starting.ready()
        starting.die()

        assertEquals(listOf("kill"), starting.sent)
        assertEquals(1, connector.leftoversEnded)
        assertEquals(Withdrawal(saved = true, ended = true), withdrawal)
    }

    @Test
    fun `a process that starts too late is reported, and still ended`() {
        val a = Viewer()
        a.load()
        a.segment()
        val starting = process
        var withdrawal: Withdrawal? = null
        client.withdrawConsent { withdrawal = it }
        clock.advance(2_000)
        assertEquals(Withdrawal(saved = true, ended = false), withdrawal)
        assertEquals(emptyList<String>(), starting.sent)

        starting.ready()

        assertEquals(listOf("kill"), starting.sent)
    }

    @Test
    fun `withdrawing while a process ends waits for that one`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        clock.advance(8_000)
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }
        assertEquals(emptyList<Withdrawal>(), results)
        assertEquals(listOf("NO_CONSENT"), a.answers)
        process.die()

        assertEquals(listOf(Withdrawal(saved = true, ended = true)), results)
        assertEquals(1, connector.connections.size)
    }

    @Test
    fun `withdrawing after the idle close waits for the kept process`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        clock.advance(30_000)
        process.done()
        connector.holdsLeftovers = true
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }
        assertEquals(1, connector.leftoversEnded)
        assertEquals(emptyList<Withdrawal>(), results)
        connector.tellLeftovers(false)

        assertEquals(listOf(Withdrawal(saved = true, ended = false)), results)
    }

    @Test
    fun `an older process that lives on is reported too`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        clock.advance(8_000 + 2_000)
        assertEquals(2, connector.connections.size)
        process.answerAll()
        connector.holdsLeftovers = true
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }
        connector.tellLeftovers(false)
        assertEquals(emptyList<Withdrawal>(), results)
        process.die()

        assertEquals(listOf(Withdrawal(saved = true, ended = false)), results)
    }

    @Test
    fun `a process that dies while idle is not started to close`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        process.die()
        clock.advance(30_000)

        assertEquals(1, connector.connections.size)
    }

    @Test
    fun `withdrawing while the model closes ends the process`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        clock.advance(30_000)
        assertEquals("close", process.sent.last())

        client.withdrawConsent {}

        assertEquals("kill", process.sent.last())
    }

    @Test
    fun `withdrawing without a process ends what is left over`() {
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }

        assertEquals(listOf(Withdrawal(saved = true, ended = true)), results)
        assertEquals(1, connector.leftoversEnded)
    }

    @Test
    fun `a process that lives on is reported after two seconds`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        val results = mutableListOf<Withdrawal>()

        client.withdrawConsent { results += it }
        clock.advance(1_999)
        assertEquals(emptyList<Withdrawal>(), results)
        clock.advance(1)

        assertEquals(listOf(Withdrawal(saved = true, ended = false)), results)
        process.die()
        assertEquals(1, results.size)
    }

    @Test
    fun `a withdrawal that is not saved is reported`() {
        val results = mutableListOf<Withdrawal>()
        folder.root.setWritable(false)
        try {
            client.withdrawConsent { results += it }
        } finally {
            folder.root.setWritable(true)
        }

        assertTrue(File(folder.root, "segmentation-consent").exists())
        assertEquals(listOf(Withdrawal(saved = false, ended = true)), results)
        val a = Viewer()
        assertFalse(a.session.load(FakeMemory(), 4, 3))
    }

    @Test
    fun `after new consent the lifted picture works again in a new process`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        client.withdrawConsent {}
        process.die()
        a.segment()
        store.grantConsent()

        a.segment()
        process.answerAll()

        assertEquals(2, connector.connections.size)
        assertEquals(listOf("mask 1", "NO_CONSENT", "mask 1"), a.answers)
        assertEquals(listOf("load 1/1 gpu", "segment 1/1 1"), process.sent)
    }

    // ---- GPU and CPU ----

    @Test
    fun `a GPU that hangs is given up after eight seconds for the CPU`() {
        val a = Viewer()
        a.load()
        a.segment()
        val gpu = process
        gpu.ready()
        clock.advance(5_000)
        gpu.done()
        clock.advance(2_999)
        assertEquals(listOf("load 1/1 gpu", "segment 1/1 1"), gpu.sent)
        clock.advance(1)
        assertEquals("kill", gpu.sent.last())
        assertTrue(store.isGpuOff)
        // The next one waits for the old process to be gone.
        assertEquals(1, connector.connections.size)
        gpu.die()

        process.answerAll()

        assertEquals(listOf("load 1/1 cpu", "segment 1/1 1"), process.sent)
        assertEquals(listOf("mask 1"), a.answers)
        assertEquals(2, connector.connections.size)
    }

    @Test
    fun `the CPU takes over even when the old process does not go`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        val old = process
        clock.advance(8_000)
        clock.advance(2_000)

        process.ready()
        old.die()
        process.answerAll()

        assertEquals(2, connector.connections.size)
        assertEquals(listOf("mask 1"), a.answers)
    }

    @Test
    fun `a GPU error leads to the CPU and is remembered`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        process.fail()
        process.die()
        process.answerAll()

        assertEquals(listOf("load 1/1 cpu", "segment 1/1 1"), process.sent)
        assertEquals(listOf("mask 1"), a.answers)
        assertTrue(store.isGpuOff)
    }

    @Test
    fun `a GPU turned off earlier is not tried`() {
        store.turnGpuOff()
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()

        assertEquals(listOf("load 1/1 cpu"), process.sent)
    }

    @Test
    fun `a native crash on the GPU is remembered, another death is not`() {
        for (crash in listOf(false, true)) {
            setUp()
            connector.crashed = crash
            val a = Viewer()
            a.load()
            a.segment()
            process.ready()
            process.die()
            process.answerAll()
            clock.advance(1_000)

            assertEquals("load ${a.session.id}/1 cpu", process.sent.first())
            assertEquals(listOf("mask 1"), a.answers)
            assertEquals(crash, store.isGpuOff)
        }
    }

    @Test
    fun `a process ended between requests is started again, on the GPU`() {
        connector.crashed = true
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        process.die()
        clock.advance(1_000)
        a.segment()
        process.answerAll()

        assertEquals(listOf("load 1/1 gpu", "segment 1/1 1"), process.sent)
        assertEquals(listOf("mask 1", "mask 1"), a.answers)
        assertFalse(store.isGpuOff)
    }

    @Test
    fun `a CPU that hangs gives one error, and the next request a new process`() {
        store.turnGpuOff()
        val a = Viewer()
        val b = Viewer()
        a.load()
        b.load()
        a.segment()
        process.ready()
        b.segment()
        clock.advance(29_999)
        assertEquals(listOf("load 1/1 cpu"), process.sent)
        clock.advance(1)
        assertEquals(listOf("load 1/1 cpu", "kill"), process.sent)
        process.die()
        process.answerAll()

        assertEquals(listOf("SEGMENTATION_FAILED"), a.answers)
        assertEquals(listOf("load 2/1 cpu", "segment 2/1 1"), process.sent)
        assertEquals(listOf("mask 1"), b.answers)
    }

    @Test
    fun `a CPU error is passed on once`() {
        store.turnGpuOff()
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        process.fail()
        process.die()
        clock.advance(60_000)

        assertEquals(listOf("SEGMENTATION_FAILED"), a.answers)
        assertEquals(1, connector.connections.size)
    }

    // ---- several viewers ----

    @Test
    fun `points only ever meet the picture of their own viewer`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        b.load()
        b.segment()
        process.answerAll()
        a.segment(more)
        process.answerAll()

        assertEquals(
            listOf(
                "load 1/1 gpu", "segment 1/1 1",
                "load 2/1 gpu", "segment 2/1 1",
                "load 1/1 gpu", "segment 1/1 2",
            ),
            process.sent,
        )
    }

    @Test
    fun `one viewer letting go leaves the other working`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        val other = b.load()
        b.segment()
        process.answerAll()

        b.session.release()
        assertTrue(other.closed)
        clock.advance(60_000)
        a.segment()
        process.answerAll()

        assertFalse("close" in process.sent)
        assertEquals(listOf("mask 1", "mask 1"), a.answers)
    }

    @Test
    fun `a waiting request is timed from when it is sent`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        b.load()
        a.segment()
        process.ready()
        b.segment()
        clock.advance(7_000)
        assertEquals(listOf("load 1/1 gpu"), process.sent)
        process.done()
        process.done()
        assertEquals("load 2/1 gpu", process.sent.last())

        clock.advance(7_999)
        assertFalse("kill" in process.sent)
        clock.advance(1)
        assertTrue("kill" in process.sent)
    }

    // ---- letting go while something runs ----

    @Test
    fun `a request let go of is cancelled at once but not repeated`() {
        val a = Viewer()
        val b = Viewer()
        val memory = a.load()
        b.load()
        a.segment()
        process.ready()
        process.done()
        b.segment()

        a.session.release()
        assertEquals(listOf("CANCELLED"), a.answers)
        assertFalse(memory.closed)
        assertEquals("segment 1/1 1", process.sent.last())
        clock.advance(8_000)
        assertTrue(memory.closed)
        assertTrue(store.isGpuOff)
        process.die()
        process.answerAll()

        assertEquals(listOf("load 2/1 cpu", "segment 2/1 1"), process.sent)
        assertEquals(listOf("mask 1"), b.answers)
        assertEquals(listOf("CANCELLED"), a.answers)
    }

    @Test
    fun `old points never meet the next picture`() {
        val a = Viewer()
        val first = a.load()
        a.segment()
        process.ready()

        val second = a.load()
        a.load()
        assertTrue(second.closed)
        a.segment(more)
        assertEquals(listOf("CANCELLED"), a.answers)
        process.done()
        assertTrue(first.closed)
        process.answerAll()

        assertEquals(listOf("load 1/1 gpu", "load 1/3 gpu", "segment 1/3 2"), process.sent)
        assertEquals(listOf("CANCELLED", "mask 1"), a.answers)
    }

    @Test
    fun `requests still waiting are cancelled with their picture`() {
        val a = Viewer()
        val b = Viewer()
        a.load()
        b.load()
        a.segment()
        process.ready()
        b.segment()

        b.session.release()
        process.answerAll()

        assertEquals(listOf("CANCELLED"), b.answers)
        assertEquals(listOf("mask 1"), a.answers)
        assertFalse(process.sent.any { "2/" in it })
    }

    @Test
    fun `a late answer to an ended request is dropped`() {
        val a = Viewer()
        a.load()
        a.segment()
        val gpu = process
        gpu.ready()
        val late = gpu.open.first()
        clock.advance(8_000)
        gpu.done()
        assertEquals(emptyList<String>(), a.answers)
        gpu.die()
        process.ready()
        gpu.open += process.open.first()
        gpu.done()
        process.open.addFirst(late)
        process.done()

        assertEquals(listOf("load 1/1 cpu"), process.sent)
    }

    @Test
    fun `an old process has no say in the repeated request`() {
        val a = Viewer()
        a.load()
        a.segment()
        val old = process
        clock.advance(8_000)
        old.die()
        old.ready()
        assertEquals(emptyList<String>(), process.sent)

        process.ready()
        old.open += process.open.first()
        old.fail()
        process.open.addFirst(99 to false)
        process.fail()
        assertEquals(listOf("load 1/1 cpu"), process.sent)
        process.answerAll()
        assertEquals(listOf("mask 1"), a.answers)
    }

    // ---- idle ----

    @Test
    fun `the model is closed thirty seconds after the last picture went`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        clock.advance(60_000)
        assertFalse("close" in process.sent)

        a.session.release()
        a.session.release()
        clock.advance(29_999)
        assertFalse("close" in process.sent)
        clock.advance(1)
        assertEquals(1, process.sent.count { it == "close" })
        process.done()
        assertEquals("unbind", process.sent.last())
        clock.advance(60_000)
        assertFalse("kill" in process.sent)
    }

    @Test
    fun `another picture in time keeps the model`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        clock.advance(20_000)
        a.load()
        clock.advance(20_000)
        a.segment()
        process.answerAll()

        assertFalse("close" in process.sent)
        assertEquals(1, connector.connections.size)
    }

    @Test
    fun `the thirty seconds start only once nothing runs`() {
        store.turnGpuOff()
        val a = Viewer()
        a.load()
        a.segment()
        process.ready()
        a.session.release()
        clock.advance(29_000)
        process.done()
        clock.advance(29_999)
        assertFalse("close" in process.sent)
        clock.advance(1)

        assertEquals("close", process.sent.last())
    }

    @Test
    fun `a request during closing waits for a new model`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        clock.advance(30_000)
        a.load()
        a.segment()
        assertEquals("close", process.sent.last())
        process.done()
        assertEquals(2, connector.connections.size)
        process.answerAll()

        assertEquals(listOf("mask 1", "mask 1"), a.answers)
    }

    @Test
    fun `closing that hangs ends the process and leaves the GPU on`() {
        val a = Viewer()
        a.load()
        a.segment()
        process.answerAll()
        a.session.release()
        clock.advance(30_000)
        clock.advance(8_000)

        assertEquals("kill", process.sent.last())
        assertFalse(store.isGpuOff)
        process.die()
        a.load()
        a.segment()
        process.ready()
        assertEquals(listOf("load 1/2 gpu"), process.sent)
    }

    @Test
    fun `a closed session lets go of its picture`() {
        val a = Viewer()
        val memory = a.load()

        a.session.release()
        a.session.release()

        assertTrue(memory.closed)
    }

    // ---- fakes ----

    private class FakeMemory : AutoCloseable {
        var closed = false

        override fun close() {
            check(!closed) { "closed twice" }
            closed = true
        }
    }

    private class FakeScheduler : Scheduler {
        private var now = 0L
        private val tasks = mutableListOf<Task>()

        private inner class Task(val at: Long, val run: () -> Unit) : Scheduler.Task {
            override fun cancel() {
                tasks -= this
            }
        }

        override fun after(millis: Long, run: () -> Unit): Scheduler.Task =
            Task(now + millis, run).also { tasks += it }

        fun advance(millis: Long) {
            val end = now + millis
            while (true) {
                val next = tasks.filter { it.at <= end }.minByOrNull { it.at } ?: break
                tasks -= next
                now = next.at
                next.run()
            }
            now = end
        }
    }

    private class FakeConnector : SegmentationConnector {
        val connections = mutableListOf<FakeConnection>()
        var leftoversEnded = 0
        var crashed = false
        var refuse = false

        override fun connect(listener: SegmentationConnector.Listener): SegmentationConnection? {
            if (refuse) return null
            return FakeConnection(listener).also { connections += it }
        }

        var holdsLeftovers = false
        private var leftovers: ((Boolean) -> Unit)? = null

        fun tellLeftovers(gone: Boolean) = leftovers!!(gone)

        override fun endLeftovers(result: (Boolean) -> Unit) {
            leftoversEnded++
            if (holdsLeftovers) leftovers = result else result(true)
        }

        override fun crashedNatively(connection: SegmentationConnection) = crashed
    }

    private class FakeConnection(
        private val listener: SegmentationConnector.Listener,
    ) : SegmentationConnection {
        val sent = mutableListOf<String>()

        /** Requests not answered yet: the number, and whether for a mask. */
        val open = ArrayDeque<Pair<Int, Boolean>>()

        private var isReady = false

        fun ready() {
            if (isReady) return
            isReady = true
            listener.onReady()
        }

        fun die() = listener.onDeath()

        fun done(mask: Int = 1) {
            val (id, wantsMask) = open.removeFirst()
            listener.onDone(id, if (wantsMask) ByteMask(mask, 1, ByteArray(mask)) else null)
        }

        fun fail() = listener.onFailed(open.removeFirst().first, "SEGMENTATION_FAILED", "broken")

        override fun load(id: Int, key: PictureKey, gpu: Boolean, picture: SessionPicture) {
            check(!(picture.memory as FakeMemory).closed)
            sent += "load ${key.session}/${key.picture} ${if (gpu) "gpu" else "cpu"}"
            open += id to false
        }

        override fun segment(id: Int, key: PictureKey, points: List<SegmentationPoint>) {
            sent += "segment ${key.session}/${key.picture} ${points.size}"
            open += id to true
        }

        override fun close(id: Int) {
            sent += "close"
            open += id to false
        }

        override fun unbind() {
            sent += "unbind"
        }

        override fun kill() {
            sent += "kill"
        }
    }
}
