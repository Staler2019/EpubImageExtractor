package com.staler2019.epud_image_extractor

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.Process
import android.os.RemoteException
import android.os.SharedMemory
import android.util.Log
import androidx.annotation.RequiresApi
import com.staler2019.epud_image_extractor.SegmentationService.Companion.memory

/** The app's main thread. */
class MainThreadScheduler : Scheduler {
    private val handler = Handler(Looper.getMainLooper())

    override fun after(millis: Long, run: () -> Unit): Scheduler.Task {
        val runnable = Runnable(run)
        handler.postDelayed(runnable, millis)
        return Scheduler.Task { handler.removeCallbacks(runnable) }
    }
}

/** Binds to [SegmentationService] and ends its process. For the main thread. */
@RequiresApi(Build.VERSION_CODES.P)
class SegmentationProcess(private val context: Context) : SegmentationConnector {
    private val activities = context.getSystemService(ActivityManager::class.java)
    private val main = Handler(Looper.getMainLooper())

    override fun connect(listener: SegmentationConnector.Listener): SegmentationConnection? {
        val binding = Binding(listener)
        val intent = Intent(context, SegmentationService::class.java)
        if (context.bindService(intent, binding, Context.BIND_AUTO_CREATE)) return binding
        binding.unbind()
        return null
    }

    override fun endLeftovers(result: (Boolean) -> Unit) {
        val pids = running()
        pids?.forEach(Process::killProcess)
        awaitEnd(pids, LEFTOVER_CHECKS, result)
    }

    /** Null when the system does not tell. */
    private fun running(): Set<Int>? = activities.runningAppProcesses
        ?.filter { it.processName == "${context.packageName}:segmentation" }
        ?.map { it.pid }
        ?.toSet()

    /** Not knowing which processes run is no proof that [pids] are gone. */
    private fun awaitEnd(pids: Set<Int>?, checks: Int, result: (Boolean) -> Unit) {
        val left = if (pids?.isEmpty() == true) pids else running()
        when {
            pids == null || left == null -> result(false)
            left.none { it in pids } -> result(true)
            checks == 0 -> result(false)
            else -> main.postDelayed({ awaitEnd(pids, checks - 1, result) }, LEFTOVER_MILLIS)
        }
    }

    override fun crashedNatively(connection: SegmentationConnection): Boolean {
        val pid = (connection as Binding).pid
        if (pid == 0 || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        return activities.getHistoricalProcessExitReasons(context.packageName, pid, 1)
            .any { it.reason == ApplicationExitInfo.REASON_CRASH_NATIVE }
    }

    private inner class Binding(
        private val listener: SegmentationConnector.Listener,
    ) : SegmentationConnection, ServiceConnection {
        var pid = 0
            private set
        private var service: Messenger? = null
        private var isBound = true
        private var isDead = false
        private val replies = Messenger(
            Handler(Looper.getMainLooper()) {
                receive(it)
                true
            },
        )

        // ---- requests ----

        override fun load(id: Int, key: PictureKey, gpu: Boolean, picture: SessionPicture) =
            send(SegmentationProtocol.LOAD, id) {
                putKey(key)
                putBoolean(SegmentationProtocol.GPU, gpu)
                putInt(SegmentationProtocol.WIDTH, picture.width)
                putInt(SegmentationProtocol.HEIGHT, picture.height)
                putParcelable(SegmentationProtocol.MEMORY, picture.memory as SharedMemory)
            }

        override fun segment(id: Int, key: PictureKey, points: List<SegmentationPoint>) =
            send(SegmentationProtocol.SEGMENT, id) {
                putKey(key)
                putFloatArray(SegmentationProtocol.POINTS, SegmentationPoint.pack(points))
            }

        override fun close(id: Int) = send(SegmentationProtocol.CLOSE, id) {}

        override fun unbind() {
            if (!isBound) return
            isBound = false
            context.unbindService(this)
        }

        override fun kill() {
            unbind()
            if (pid != 0) {
                // Its binder tells when it is gone.
                Process.killProcess(pid)
            } else {
                // Not connected yet, so it was never asked to load a model.
                endLeftovers {}
                main.post(::died)
            }
        }

        private fun send(what: Int, id: Int, fill: Bundle.() -> Unit) {
            val message = Message.obtain(null, what, id, 0)
            message.data = Bundle().apply(fill)
            message.replyTo = replies
            try {
                service?.send(message)
            } catch (e: RemoteException) {
                // Its death is reported on its own.
                Log.w(TAG, "The segmentation process is gone", e)
            }
        }

        private fun Bundle.putKey(key: PictureKey) {
            putInt(SegmentationProtocol.SESSION, key.session)
            putInt(SegmentationProtocol.PICTURE, key.picture)
        }

        // ---- answers ----

        private fun receive(message: Message) {
            when (message.what) {
                SegmentationProtocol.DONE -> done(message)
                SegmentationProtocol.FAILED -> listener.onFailed(
                    message.arg1,
                    message.data.getString(SegmentationProtocol.CODE)!!,
                    message.data.getString(SegmentationProtocol.REASON)!!,
                )
            }
        }

        private fun done(message: Message) {
            if (message.arg1 == CONNECT_ID) {
                pid = message.arg2
                listener.onReady()
                return
            }
            val memory = message.data.memory(SegmentationProtocol.MEMORY)
            if (memory == null) {
                listener.onDone(message.arg1, null)
                return
            }
            val mask = memory.use {
                read(
                    it,
                    message.data.getInt(SegmentationProtocol.WIDTH),
                    message.data.getInt(SegmentationProtocol.HEIGHT),
                )
            }
            if (mask != null) {
                listener.onDone(message.arg1, mask)
            } else {
                listener.onFailed(message.arg1, "SEGMENTATION_FAILED", "Invalid mask")
            }
        }

        private fun read(memory: SharedMemory, width: Int, height: Int): ByteMask? {
            if (width < 1 || height < 1 || width.toLong() * height != memory.size.toLong()) {
                return null
            }
            val buffer = memory.mapReadOnly()
            try {
                return ByteMask(width, height, ByteArray(memory.size).also { buffer.get(it) })
            } finally {
                SharedMemory.unmap(buffer)
            }
        }

        // ---- the binding ----

        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (!isBound || service != null) return
            try {
                binder.linkToDeath({ main.post(::died) }, 0)
            } catch (_: RemoteException) {
                died()
                return
            }
            service = Messenger(binder)
            send(SegmentationProtocol.CONNECT, CONNECT_ID) {
                putBinder(SegmentationProtocol.CLIENT, life)
            }
        }

        override fun onServiceDisconnected(name: ComponentName) = died()

        override fun onBindingDied(name: ComponentName) = died()

        override fun onNullBinding(name: ComponentName) = died()

        private fun died() {
            if (isDead) return
            isDead = true
            // Otherwise the system would start the service again.
            unbind()
            listener.onDeath()
        }
    }

    private companion object {
        const val TAG = "Segmentation"

        /** Together the two seconds a process has to end. */
        const val LEFTOVER_CHECKS = 20
        const val LEFTOVER_MILLIS = 100L

        /** The client numbers its requests from 1. */
        const val CONNECT_ID = 0

        /** Dies with this process, and takes the other one along. */
        val life = Binder()
    }
}
