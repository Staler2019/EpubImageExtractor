package com.staler2019.epud_image_extractor

/** Runs things later on the thread it belongs to. */
interface Scheduler {
    fun after(millis: Long, run: () -> Unit): Task

    fun interface Task {
        fun cancel()
    }
}

/** Reaches the `:segmentation` process. */
interface SegmentationConnector {
    /** Starts the process and binds to it; null when that is refused. */
    fun connect(listener: Listener): SegmentationConnection?

    /**
     * Ends every process there is, bound or not. [result] tells whether they
     * are gone within two seconds.
     */
    fun endLeftovers(result: (Boolean) -> Unit)

    /** Whether the process of [connection] died in native code. */
    fun crashedNatively(connection: SegmentationConnection): Boolean

    interface Listener {
        fun onReady()

        /** [mask] comes with the answer to `segment` only. */
        fun onDone(id: Int, mask: ByteMask?)

        fun onFailed(id: Int, code: String, reason: String)

        /** The process is gone, by itself or after `kill`. */
        fun onDeath()
    }
}

/** One binding to the process. Every request is answered with its `id`. */
interface SegmentationConnection {
    fun load(id: Int, key: PictureKey, gpu: Boolean, picture: SessionPicture)

    fun segment(id: Int, key: PictureKey, points: List<SegmentationPoint>)

    /** Closes the model; MediaPipe sends its statistics then. */
    fun close(id: Int)

    /** Lets the process go. */
    fun unbind()

    /** Ends a process that is ready at once, so that nothing more is sent. */
    fun kill()
}

/** A picture kept for as long as points may refer to it. */
class SessionPicture(
    val number: Int,
    val width: Int,
    val height: Int,
    val memory: AutoCloseable,
)

sealed interface SegmentationAnswer {
    class Found(val mask: ByteMask) : SegmentationAnswer

    class Failed(val code: String, val reason: String) : SegmentationAnswer
}

/** Whether the withdrawal was [saved], and whether the process [ended]. */
data class Withdrawal(val saved: Boolean, val ended: Boolean)

/**
 * Asks the `:segmentation` process for masks. One instance serves the whole
 * app, on the main thread; each viewer has a [Session] of its own.
 *
 * Nothing is sent without consent. One request runs at a time, the others wait
 * in order. The GPU is tried first; when it fails, hangs or takes the process
 * down, the request is repeated on the CPU, which then stays in use.
 */
class SegmentationClient(
    private val store: SegmentationStore,
    private val connector: SegmentationConnector,
    private val scheduler: Scheduler,
) {
    private val sessions = mutableListOf<Session>()
    private val waiting = ArrayDeque<Request>()
    private var running: Request? = null
    private var link: Link? = null

    /** The process told to end, until it has. */
    private var ending: Link? = null
    private var timeout: Scheduler.Task? = null
    private var idle: Scheduler.Task? = null

    /** Set once the GPU failed, whatever the reason. */
    private var gpuFailed = false
    private val gpu get() = !gpuFailed && !store.isGpuOff
    private var lastId = 0

    /** Whether the user agreed to the notice as it reads now. */
    val hasConsent get() = store.hasConsent

    val isWithdrawalUnsaved get() = store.isWithdrawalUnsaved

    init {
        if (!store.hasConsent) connector.endLeftovers {}
    }

    fun openSession(): Session = Session(sessions.size + 1).also { sessions += it }

    /** One viewer's pictures and requests. */
    inner class Session(val id: Int) {
        internal var picture: SessionPicture? = null
        private var pictures = 0

        /**
         * Makes a picture current and takes over [memory]. Requests about the
         * one before are cancelled. Returns false without consent.
         */
        fun load(memory: AutoCloseable, width: Int, height: Int): Boolean {
            drop(this)
            if (!store.hasConsent) {
                memory.close()
                return false
            }
            picture = SessionPicture(++pictures, width, height, memory)
            idle?.cancel()
            return true
        }

        /** Finds the object at [points] of the current picture. */
        fun segment(points: List<SegmentationPoint>, answer: (SegmentationAnswer) -> Unit) {
            val picture = picture
            if (!store.hasConsent) {
                answer(NO_CONSENT)
            } else if (picture == null) {
                answer(SegmentationAnswer.Failed("NO_PICTURE", "No picture loaded"))
            } else {
                waiting += Request(this, picture, points, answer)
                next()
            }
        }

        fun release() {
            drop(this)
            next()
        }
    }

    /** Returns whether the consent was saved; it does not count otherwise. */
    fun grantConsent(): Boolean = store.grantConsent()

    /**
     * Forgets the consent and ends the process, and any that is left over.
     * [result] comes once all are gone, or when one is not within two seconds.
     */
    fun withdrawConsent(result: (Withdrawal) -> Unit) {
        val saved = store.withdrawConsent()
        val unanswered = listOfNotNull(running) + waiting
        waiting.clear()
        if ((link ?: ending)?.isReady == false) {
            // Still starting, so still bound: the system would start it again
            // if it were ended as a leftover now.
            end { ended ->
                if (ended) {
                    connector.endLeftovers { result(Withdrawal(saved, it)) }
                } else {
                    result(Withdrawal(saved, ended = false))
                }
            }
        } else {
            val ends = mutableListOf<Boolean>()
            val report = { ended: Boolean ->
                ends += ended
                if (ends.size == 2) result(Withdrawal(saved, ends.all { it }))
            }
            end(report)
            connector.endLeftovers(report)
        }
        running?.let(::finish)
        unanswered.forEach { it.reply(NO_CONSENT) }
    }

    // ---- requests -----------------------------------------------------------

    private class Request(
        val session: Session?,
        val picture: SessionPicture?,
        val points: List<SegmentationPoint>,
        private var answer: ((SegmentationAnswer) -> Unit)?,
    ) {
        /** The number of the message under way. */
        var id = 0

        val key get() = PictureKey(session!!.id, picture!!.number)

        /** Whether an answer is still wanted. */
        val isWanted get() = answer != null

        fun reply(value: SegmentationAnswer) {
            val answer = answer ?: return
            this.answer = null
            answer(value)
        }
    }

    /** Cancels what [session] asked for and lets go of its picture. */
    private fun drop(session: Session) {
        val picture = session.picture ?: return
        session.picture = null
        val running = running
        if (running?.picture === picture) {
            // Its memory is closed when it ends.
            running.reply(CANCELLED)
        } else {
            picture.memory.close()
        }
        val cancelled = waiting.filter { it.session === session }
        waiting -= cancelled.toSet()
        cancelled.forEach { it.reply(CANCELLED) }
    }

    private fun next() {
        if (running != null) return
        idle?.cancel()
        val request = waiting.removeFirstOrNull()
        if (request != null) {
            start(request)
        } else if (link != null && sessions.all { it.picture == null }) {
            idle = scheduler.after(IDLE_MILLIS) { closeModel() }
        }
    }

    private fun start(request: Request) {
        running = request
        // Binding again before the old process is gone could reach it.
        if (ending != null) return
        val link = link ?: Link().also { link = it }
        timeout = scheduler.after(if (gpu) GPU_MILLIS else CPU_MILLIS) {
            fail("SEGMENTATION_FAILED", "The segmentation took too long", remember = true)
        }
        if (!link.connect()) {
            this.link = null
            finish(request)
            request.reply(
                SegmentationAnswer.Failed("SEGMENTATION_FAILED", "The segmentation cannot start"),
            )
            next()
        } else if (link.isReady) {
            send()
        }
    }

    /** Sends the next message of the running request. */
    private fun send() {
        val request = running ?: return
        val link = link!!
        request.id = ++lastId
        if (request.picture == null) {
            link.connection!!.close(request.id)
        } else if (link.holds != request.key) {
            link.connection!!.load(request.id, request.key, gpu, request.picture)
        } else {
            link.connection!!.segment(request.id, request.key, request.points)
        }
    }

    private fun closeModel() {
        start(Request(session = null, picture = null, points = emptyList(), answer = null))
    }

    /** Ends the running request without starting another. */
    private fun finish(request: Request) {
        timeout?.cancel()
        running = null
        val picture = request.picture ?: return
        if (request.session!!.picture !== picture) picture.memory.close()
    }

    /**
     * The running request failed: the process ends, since its thread may still
     * hang. After the GPU the CPU gets a try, if an answer is still wanted.
     */
    private fun fail(code: String, reason: String, remember: Boolean) {
        val request = running!!
        val wasOnGpu = gpu && request.picture != null
        finish(request)
        end {}
        if (wasOnGpu) {
            gpuFailed = true
            if (remember) store.turnGpuOff()
        }
        if (wasOnGpu && request.isWanted) {
            start(request)
        } else {
            request.reply(SegmentationAnswer.Failed(code, reason))
            next()
        }
    }

    // ---- the process --------------------------------------------------------

    /** Ends the process; [result] tells whether it is gone within two seconds. */
    private fun end(result: (Boolean) -> Unit) {
        idle?.cancel()
        val link = link
        this.link = null
        if (link?.connection == null) {
            val ending = ending
            if (ending == null) result(true) else ending.onEnded += result
            return
        }
        ending = link
        link.onEnded += result
        scheduler.after(END_MILLIS) { link.ended(false) }
        // The system does not list a process that is still starting, so that one
        // is ended as soon as it answers. It has no model until then.
        if (link.isReady) link.connection!!.kill() else link.isUnwanted = true
    }

    /** What is known about one process. Late messages of old ones are dropped. */
    private inner class Link : SegmentationConnector.Listener {
        var connection: SegmentationConnection? = null
        var isReady = false

        /** Whether the process ends as soon as it is ready. */
        var isUnwanted = false

        /** The picture the process has. */
        var holds: PictureKey? = null
        val onEnded = mutableListOf<(Boolean) -> Unit>()

        fun connect(): Boolean {
            if (connection == null) connection = connector.connect(this)
            return connection != null
        }

        fun ended(gone: Boolean) {
            if (ending !== this) return
            ending = null
            onEnded.forEach { it(gone) }
            // Whoever asked in the meantime waits as the running one.
            running?.let(::start)
        }

        override fun onReady() {
            if (isUnwanted) {
                connection!!.kill()
                return
            }
            if (link !== this) return
            isReady = true
            send()
        }

        override fun onDone(id: Int, mask: ByteMask?) {
            val request = running
            if (link !== this || request?.id != id) return
            if (request.picture == null) {
                finish(request)
                link = null
                connection!!.unbind()
                next()
            } else if (holds != request.key) {
                holds = request.key
                if (request.isWanted) {
                    send()
                } else {
                    finish(request)
                    next()
                }
            } else {
                finish(request)
                if (mask != null) request.reply(SegmentationAnswer.Found(mask))
                next()
            }
        }

        override fun onFailed(id: Int, code: String, reason: String) {
            if (link === this && running?.id == id) fail(code, reason, remember = true)
        }

        override fun onDeath() {
            if (ending === this) {
                ended(true)
                return
            }
            if (link !== this) return
            link = null
            idle?.cancel()
            val dead = connection!!
            if (running == null) return
            if (gpu) {
                // The system knows the reason a moment later.
                scheduler.after(REASON_MILLIS) {
                    if (connector.crashedNatively(dead)) store.turnGpuOff()
                }
            }
            fail("SEGMENTATION_FAILED", "The segmentation stopped", remember = false)
        }
    }

    private companion object {
        const val GPU_MILLIS = 8_000L
        const val CPU_MILLIS = 30_000L
        const val IDLE_MILLIS = 30_000L
        const val END_MILLIS = 2_000L
        const val REASON_MILLIS = 1_000L

        val NO_CONSENT = SegmentationAnswer.Failed("NO_CONSENT", "No consent")
        val CANCELLED = SegmentationAnswer.Failed("CANCELLED", "Another picture took over")
    }
}
