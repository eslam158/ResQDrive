package com.example.risk_drive.service

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import android.util.Log

/**
 * Restarts crash monitoring after a phone reboot or an app update, but only if
 * the user had monitoring switched on (and never pressed Stop).
 * Android may refuse a background foreground-service start (for example when
 * "Allow all the time" location is not granted). That is caught and logged.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val prefs = context.getSharedPreferences(MonitoringService.PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(MonitoringService.KEY_ENABLED, false)) return

        // A location foreground service cannot reliably be started from the
        // background unless the app has the background-location grant.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(
                context, Manifest.permission.ACCESS_BACKGROUND_LOCATION
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            Log.w("RESQ", "[BOOT] restart skipped: background location permission is not granted")
            return
        }

        val gate = prefs.getBoolean(MonitoringService.EXTRA_SPEED_GATE, true)
        try {
            MonitoringService.start(context, gate)
            Log.i("RESQ", "[BOOT] monitoring restart requested")
        } catch (e: Exception) {
            Log.e("RESQ", "[BOOT] could not restart monitoring: ${e.message}")
        }
    }
}
