package com.staler2019.epud_image_extractor

import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Message
import android.os.Messenger
import android.os.Process
import android.os.RemoteException
import android.os.SharedMemory
import android.system.OsConstants
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * The messages between [SegmentationClient] and [SegmentationService].
 *
 * Every request carries its number in `arg1` and is answered once, with
 * [DONE] or [FAILED] and the same number.
 */
object SegmentationProtocol {
    /** Binds the service's life to [CLIENT]; answered with the pid in `arg2`. */
    const val CONNECT = 1

    /** Takes [SESSION], [PICTURE], [GPU], [WIDTH], [HEIGHT] and [MEMORY]. */
    const val LOAD = 2

    /** Takes [SESSION], [PICTURE] and [POINTS]; [DONE] brings the mask. */
    const val SEGMENT = 3

    /** Lets go of the model. MediaPipe sends its statistics here. */
    const val CLOSE = 4

    const val DONE = 10
    const val FAILED = 11

    const val CLIENT = "client"
    const val SESSION = "session"
    const val PICTURE = "picture"
    const val GPU = "gpu"
    const val WIDTH = "width"
    const val HEIGHT = "height"
    const val MEMORY = "memory"
    const val POINTS = "points"
    const val CODE = "code"
    const val REASON = "reason"
}

/**
 * Runs MediaPipe in a process of its own (`:segmentation`), so that the app can
 * end it: when a GPU driver hangs, and when consent is withdrawn. Ending it is
 * the only way to keep the statistics not yet sent from being sent, since
 * closing the model sends them. For that reason neither [onUnbind] nor
 * [onDestroy] closes the model.
 */
@RequiresApi(Build.VERSION_CODES.P)
class SegmentationService : Service() {
    private lateinit var thread: HandlerThread
    private lateinit var messenger: Messenger

    /** On [thread] only. */
    private val segmenter = Segmenter { gpu -> MediaPipeModel(this, gpu) }

    override fun onCreate() {
        super.onCreate()
        thread = HandlerThread("segmentation").apply { start() }
        messenger = Messenger(
            Handler(thread.looper) {
                handle(it)
                true
            },
        )
    }

    override fun onBind(intent: Intent): IBinder = messenger.binder

    override fun onDestroy() {
        thread.quitSafely()
        super.onDestroy()
    }

    private fun handle(message: Message) {
        val id = message.arg1
        val replyTo = message.replyTo ?: return
        try {
            when (message.what) {
                SegmentationProtocol.CONNECT -> {
                    connect(message.data)
                    replyTo.send(answer(SegmentationProtocol.DONE, id, Process.myPid()))
                }
                SegmentationProtocol.LOAD -> {
                    load(message.data)
                    replyTo.send(answer(SegmentationProtocol.DONE, id))
                }
                SegmentationProtocol.SEGMENT -> sendMask(replyTo, id, segment(message.data))
                SegmentationProtocol.CLOSE -> {
                    segmenter.close()
                    replyTo.send(answer(SegmentationProtocol.DONE, id))
                }
            }
        } catch (e: RemoteException) {
            Log.w(TAG, "The app is gone", e)
            Process.killProcess(Process.myPid())
        } catch (e: Exception) {
            Log.w(TAG, "Request ${message.what} failed", e)
            fail(replyTo, id, e)
        } catch (e: LinkageError) {
            // A native library that does not load.
            Log.w(TAG, "Request ${message.what} failed", e)
            fail(replyTo, id, e)
        }
    }

    /** Ends this process with the app: nothing may run on without it. */
    private fun connect(data: Bundle) {
        data.getBinder(SegmentationProtocol.CLIENT)!!.linkToDeath(
            { Process.killProcess(Process.myPid()) },
            0,
        )
    }

    private fun load(data: Bundle) {
        val memory = data.memory(SegmentationProtocol.MEMORY)
        requireNotNull(memory) { "No picture" }
        memory.use {
            val width = data.getInt(SegmentationProtocol.WIDTH)
            val height = data.getInt(SegmentationProtocol.HEIGHT)
            require(SegmentationLimits.isPicture(width, height, it.size.toLong())) {
                "Invalid picture"
            }
            val rgba = it.mapReadOnly()
            try {
                segmenter.load(data.key(), data.getBoolean(SegmentationProtocol.GPU), width, height, rgba)
            } finally {
                SharedMemory.unmap(rgba)
            }
        }
    }

    private fun segment(data: Bundle): ByteMask {
        val points = SegmentationPoint.unpack(data.getFloatArray(SegmentationProtocol.POINTS))
        require(points != null && SegmentationLimits.arePoints(points)) { "Invalid points" }
        return segmenter.segment(data.key(), points)
    }

    private fun sendMask(replyTo: Messenger, id: Int, mask: ByteMask) {
        sharedMemoryOf(mask.values).use { memory ->
            replyTo.send(
                answer(SegmentationProtocol.DONE, id).apply {
                    data = Bundle().apply {
                        putInt(SegmentationProtocol.WIDTH, mask.width)
                        putInt(SegmentationProtocol.HEIGHT, mask.height)
                        putParcelable(SegmentationProtocol.MEMORY, memory)
                    }
                },
            )
        }
    }

    private fun fail(replyTo: Messenger, id: Int, error: Throwable) {
        val code = if (error is WrongPictureException) "WRONG_PICTURE" else "SEGMENTATION_FAILED"
        try {
            replyTo.send(
                answer(SegmentationProtocol.FAILED, id).apply {
                    data = Bundle().apply {
                        putString(SegmentationProtocol.CODE, code)
                        putString(
                            SegmentationProtocol.REASON,
                            error.message ?: error.javaClass.simpleName,
                        )
                    }
                },
            )
        } catch (e: RemoteException) {
            Log.w(TAG, "The app is gone", e)
        }
    }

    private fun answer(what: Int, id: Int, value: Int = 0): Message =
        Message.obtain(null, what, id, value)

    private fun Bundle.key() = PictureKey(
        getInt(SegmentationProtocol.SESSION),
        getInt(SegmentationProtocol.PICTURE),
    )

    companion object {
        private const val TAG = "Segmentation"

        /** [bytes] in memory that another process can read, not write. */
        fun sharedMemoryOf(bytes: ByteArray): SharedMemory {
            val memory = SharedMemory.create("segmentation", bytes.size)
            val buffer = memory.mapReadWrite()
            try {
                buffer.put(bytes)
            } finally {
                SharedMemory.unmap(buffer)
            }
            memory.setProtect(OsConstants.PROT_READ)
            return memory
        }

        fun Bundle.memory(name: String): SharedMemory? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                getParcelable(name, SharedMemory::class.java)
            } else {
                @Suppress("DEPRECATION")
                getParcelable(name)
            }
    }
}
