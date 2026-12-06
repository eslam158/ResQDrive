package com.example.risk_drive.bridge

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Native -> Flutter event pipe. Anything (Activity today, Foreground Service later)
 * can call emit(); the Flutter side attaches/detaches the sink.
 */
object EventBus {
    @Volatile
    var sink: EventChannel.EventSink? = null

    private val main = Handler(Looper.getMainLooper())

    fun emit(event: Map<String, Any?>) {
        val send = Runnable { sink?.success(event) }
        if (Looper.myLooper() == Looper.getMainLooper()) send.run() else main.post(send)
    }
}
