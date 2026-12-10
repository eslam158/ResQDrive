package com.example.risk_drive.bridge

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel

/**
 * Native -> Flutter event pipe. Anything (Activity today, Foreground Service later)
 * can call emit(); the Flutter side attaches/detaches the sink.
 *
 * Crash events are kept when no Flutter UI is attached: the countdown and the
 * automatic SMS only exist in Dart, so dropping the event means the contacts
 * are never messaged. A buffered crash is replayed as soon as a sink attaches,
 * and dropped when it is older than REPLAY_WINDOW_MS.
 */
object EventBus {
    private const val TAG = "RESQ"
    private const val MAX_BUFFERED = 5
    private const val REPLAY_WINDOW_MS = 5 * 60 * 1000L

    @Volatile
    var sink: EventChannel.EventSink? = null
        private set

    private val main = Handler(Looper.getMainLooper())
    private val buffered = ArrayList<Pair<Map<String, Any?>, Long>>()

    fun emit(event: Map<String, Any?>) {
        val send = Runnable {
            val current = sink
            if (current != null) {
                current.success(event)
            } else if (event["type"] == "crash") {
                buffer(event)
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) send.run() else main.post(send)
    }

    fun attach(events: EventChannel.EventSink?) {
        sink = events
        flush()
    }

    fun detach() {
        sink = null
    }

    private fun buffer(event: Map<String, Any?>) {
        val now = System.currentTimeMillis()
        buffered.add(event to now)
        while (buffered.size > MAX_BUFFERED) buffered.removeAt(0)
        Log.w(TAG, "[EVENT] no Flutter UI attached; buffered crash event for replay")
    }

    private fun flush() {
        val current = sink ?: return
        if (buffered.isEmpty()) return
        val now = System.currentTimeMillis()
        val pending = buffered.toList()
        buffered.clear()
        for ((event, at) in pending) {
            if (now - at > REPLAY_WINDOW_MS) {
                Log.w(TAG, "[EVENT] dropped stale crash event (${(now - at) / 1000}s old)")
                continue
            }
            Log.i(TAG, "[EVENT] replaying crash event to Flutter")
            current.success(event)
        }
    }
}
