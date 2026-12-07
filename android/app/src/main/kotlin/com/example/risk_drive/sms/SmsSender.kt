package com.example.risk_drive.sms

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger

/**
 * Sends one SMS without opening the composer. Reports success only when the
 * phone's radio/carrier accepted every part (RESULT_OK on the "sent" callback).
 * "Sent" is NOT "delivered".
 */
object SmsSender {
    private const val TAG = "RESQ"
    private const val TIMEOUT_MS = 30_000L
    private val requestCodes = AtomicInteger(0)

    fun hasPermission(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS) ==
            PackageManager.PERMISSION_GRANTED

    /** onResult(true, null) on success, onResult(false, code) otherwise. Called once, on the main thread. */
    fun send(context: Context, phone: String, body: String, onResult: (Boolean, String?) -> Unit) {
        val app = context.applicationContext
        if (!hasPermission(app)) { onResult(false, "NO_PERMISSION"); return }
        if (phone.isBlank() || body.isBlank()) { onResult(false, "EMPTY"); return }

        val main = Handler(Looper.getMainLooper())
        try {
            val manager: SmsManager =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    app.getSystemService(SmsManager::class.java)
                else
                    @Suppress("DEPRECATION") SmsManager.getDefault()
            val parts = manager.divideMessage(body)
            val action = "com.example.risk_drive.SMS_SENT_" + UUID.randomUUID()
            val remaining = AtomicInteger(parts.size)
            var finished = false
            lateinit var receiver: BroadcastReceiver

            fun finish(ok: Boolean, code: String?) {
                if (finished) return
                finished = true
                try { app.unregisterReceiver(receiver) } catch (_: Exception) {}
                onResult(ok, code)
            }

            receiver = object : BroadcastReceiver() {
                override fun onReceive(c: Context?, i: Intent?) {
                    if (resultCode != Activity.RESULT_OK) {
                        finish(false, "RESULT_$resultCode")
                    } else if (remaining.decrementAndGet() == 0) {
                        finish(true, null)
                    }
                }
            }
            val filter = IntentFilter(action)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                app.registerReceiver(receiver, filter)
            }
            main.postDelayed({ finish(false, "TIMEOUT") }, TIMEOUT_MS)

            val sentIntents = ArrayList<PendingIntent>()
            for (p in parts.indices) {
                sentIntents.add(
                    PendingIntent.getBroadcast(
                        app, requestCodes.incrementAndGet(),
                        Intent(action).setPackage(app.packageName),
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                    )
                )
            }
            manager.sendMultipartTextMessage(phone, null, parts, sentIntents, null)
        } catch (e: Exception) {
            Log.e(TAG, "[SMS] send failed: ${e.message}")
            main.post { onResult(false, "EXCEPTION") }
        }
    }
}
