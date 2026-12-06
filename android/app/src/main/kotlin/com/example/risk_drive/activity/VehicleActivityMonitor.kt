package com.example.risk_drive.activity

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionRequest
import com.google.android.gms.location.DetectedActivity

/**
 * Asks Google Play Services (Activity Recognition Transition API) to tell us when the phone
 * ENTERS / EXITS the IN_VEHICLE state. Google does the detection on-device with low-power
 * sensors, so our app does not run any sensor or GPS itself while waiting.
 *
 * Results arrive in VehicleTransitionReceiver -> MonitoringController.onVehicleTransition().
 */
class VehicleActivityMonitor(context: Context) {

    private val appContext = context.applicationContext
    private val client = ActivityRecognition.getClient(appContext)
    private var registered = false

    fun hasPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(appContext, Manifest.permission.ACTIVITY_RECOGNITION) ==
            PackageManager.PERMISSION_GRANTED

    /** Play Services present (many Huawei phones don't have it) AND the permission is granted. */
    val isAvailable: Boolean
        get() = hasPermission() &&
            GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(appContext) == ConnectionResult.SUCCESS

    @SuppressLint("MissingPermission")
    fun start(onResult: (Boolean) -> Unit) {
        if (registered) { onResult(true); return }
        val request = ActivityTransitionRequest(
            listOf(
                transition(ActivityTransition.ACTIVITY_TRANSITION_ENTER),
                transition(ActivityTransition.ACTIVITY_TRANSITION_EXIT)
            )
        )
        try {
            client.requestActivityTransitionUpdates(request, pendingIntent())
                .addOnSuccessListener {
                    registered = true
                    Log.i(TAG, "[VEHICLE] transition updates registered")
                    onResult(true)
                }
                .addOnFailureListener { e ->
                    Log.e(TAG, "[VEHICLE] register failed: ${e.message}")
                    onResult(false)
                }
        } catch (e: SecurityException) {
            Log.e(TAG, "[VEHICLE] no permission: ${e.message}")
            onResult(false)
        }
    }

    @SuppressLint("MissingPermission")
    fun stop() {
        if (!registered) return
        registered = false
        try {
            client.removeActivityTransitionUpdates(pendingIntent())
        } catch (e: SecurityException) { /* nothing to clean */ }
    }

    private fun transition(type: Int) = ActivityTransition.Builder()
        .setActivityType(DetectedActivity.IN_VEHICLE)
        .setActivityTransition(type)
        .build()

    private fun pendingIntent(): PendingIntent {
        val intent = Intent(appContext, VehicleTransitionReceiver::class.java).setAction(ACTION)
        // Play Services adds extras to this intent -> it must be MUTABLE on Android 12+
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(appContext, 2002, intent, flags)
    }

    companion object {
        private const val TAG = "RESQ"
        const val ACTION = "com.example.resqdrive.VEHICLE_TRANSITION"
    }
}
