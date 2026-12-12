package com.example.risk_drive.emergency

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** "I'm OK" button of the crash notification -> cancels the native countdown. */
class EmergencyActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == NativeEmergency.ACTION_IM_OK) NativeEmergency.cancel(context)
    }
}
