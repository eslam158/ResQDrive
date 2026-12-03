package com.example.risk_drive.service

import android.content.Context
import com.example.risk_drive.MonitoringController

/**
 * Process-wide owner of the ONE MonitoringController.
 *  - the Foreground Service starts/stops monitoring on it
 *  - the Activity only asks it for status / permissions / stopAlarm
 *  - release() frees the TFLite model, thread pool and TTS engine when monitoring ends
 * All calls on the main thread.
 */
object MonitoringHost {
    private var controller: MonitoringController? = null

    fun get(context: Context): MonitoringController =
        controller ?: MonitoringController(context.applicationContext).also { controller = it }

    fun peek(): MonitoringController? = controller

    fun release() {
        controller?.release()
        controller = null
    }
}
