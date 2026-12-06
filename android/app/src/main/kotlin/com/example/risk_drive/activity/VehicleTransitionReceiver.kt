package com.example.risk_drive.activity

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.example.risk_drive.service.MonitoringHost
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionResult
import com.google.android.gms.location.DetectedActivity

/** Receives IN_VEHICLE enter/exit from Play Services and forwards it to the controller. */
class VehicleTransitionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!ActivityTransitionResult.hasResult(intent)) return
        val result = ActivityTransitionResult.extractResult(intent) ?: return
        for (event in result.transitionEvents) {
            if (event.activityType != DetectedActivity.IN_VEHICLE) continue
            val entered = event.transitionType == ActivityTransition.ACTIVITY_TRANSITION_ENTER
            // events are chronological, so the last one wins
            MonitoringHost.peek()?.onVehicleTransition(entered)
        }
    }
}
