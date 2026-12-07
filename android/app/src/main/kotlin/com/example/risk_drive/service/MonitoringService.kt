package com.example.risk_drive.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.content.ContextCompat
import com.example.risk_drive.MainActivity

/**
 * Keeps crash monitoring alive when the app is closed / screen is off.
 * The MonitoringController (sensors + GPS + model) lives in MonitoringHost, not in the Activity.
 */
class MonitoringService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            setEnabled(this, false)        // user pressed Stop: do not restart after boot
            stopSelf()
            return START_NOT_STICKY
        }

        // Must be called within a few seconds of startForegroundService()
        if (!enterForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }

        // intent == null  -> Android restarted us after killing the process: reuse the saved choice
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val gate = intent?.getBooleanExtra(EXTRA_SPEED_GATE, true) ?: prefs.getBoolean(EXTRA_SPEED_GATE, true)
        prefs.edit().putBoolean(EXTRA_SPEED_GATE, gate).apply()
        if (intent != null) setEnabled(this, true)   // explicit start (app or boot), remember it

        MonitoringHost.get(this).start(gate)
        return START_STICKY
    }

    override fun onDestroy() {
        Log.i("RESQ", "[SERVICE] destroyed -> releasing controller")
        MonitoringHost.release()     // stops sensors + GPS + wake lock, frees model / TTS memory
        super.onDestroy()
    }

    // ------------------------------------------------------------------ notification

    private fun enterForeground(): Boolean {
        return try {
            val n = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIF_ID, n)
            }
            true
        } catch (e: Exception) {
            // e.g. SecurityException when location permission is missing (Android 14+)
            Log.e("RESQ", "[SERVICE] cannot enter foreground: ${e.message}")
            false
        }
    }

    private fun buildNotification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Crash monitoring", NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) }   // LOW = silent, no heads-up
            )
        }
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), flags)
        val stop = PendingIntent.getService(
            this, 1, Intent(this, MonitoringService::class.java).setAction(ACTION_STOP), flags
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        return builder
            .setContentTitle("ResQDrive is protecting you")
            .setContentText("Crash monitoring is active")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation) // TODO: replace with a monochrome app icon
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(stopAction(stop))
            .build()
    }

    @Suppress("DEPRECATION")
    private fun stopAction(pi: PendingIntent) = Notification.Action.Builder(0, "Stop", pi).build()

    companion object {
        const val ACTION_STOP = "com.example.resqdrive.STOP"
        const val EXTRA_SPEED_GATE = "speedGate"
        const val KEY_ENABLED = "monitoringEnabled"
        const val PREFS = "resqdrive_prefs"
        private const val CHANNEL_ID = "resq_monitoring"
        private const val NOTIF_ID = 1001

        fun start(context: Context, speedGate: Boolean) {
            val i = Intent(context, MonitoringService::class.java).putExtra(EXTRA_SPEED_GATE, speedGate)
            ContextCompat.startForegroundService(context, i)
        }

        private fun setEnabled(context: Context, enabled: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_ENABLED, enabled).apply()
        }

        fun stop(context: Context) {
            setEnabled(context, false)
            context.stopService(Intent(context, MonitoringService::class.java))
        }
    }
}
