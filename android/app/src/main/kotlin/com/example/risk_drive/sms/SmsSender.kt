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
 *
 * Needs no internet: the SMS stack only uses the cellular radio.
 *
 * Every attempt is logged with the tag "RESQ" so a real-device test can be read
 * back with:  adb logcat -s RESQ
 */
object SmsSender {
    private const val TAG = "RESQ"
    private const val TIMEOUT_MS = 20_000L
    private val requestCodes = AtomicInteger(0)

    fun hasPermission(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS) ==
            PackageManager.PERMISSION_GRANTED

    private fun mask(phone: String): String =
        if (phone.length <= 4) phone else "***" + phone.takeLast(4)

    /** onResult(true, null) on success, onResult(false, code) otherwise. Called once, on the main thread. */
    fun send(context: Context, phone: String, body: String, onResult: (Boolean, String?) -> Unit) {
        val app = context.applicationContext
        if (!hasPermission(app)) {
            Log.w(TAG, "[SMS] refused: SEND_SMS not granted")
            onResult(false, "NO_PERMISSION")
            return
        }
        if (phone.isBlank() || body.isBlank()) {
            Log.w(TAG, "[SMS] refused: empty phone or body")
            onResult(false, "EMPTY")
            return
        }

        val main = Handler(Looper.getMainLooper())
        try {
            val manager: SmsManager =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    app.getSystemService(SmsManager::class.java)
                else
                    @Suppress("DEPRECATION") SmsManager.getDefault()
            val parts = manager.divideMessage(body)
            Log.i(TAG, "[SMS] sending ${parts.size} part(s) (${body.length} chars) to ${mask(phone)}")

            val action = "com.example.risk_drive.SMS_SENT_" + UUID.randomUUID()
            val remaining = AtomicInteger(parts.size)
            var finished = false
            lateinit var receiver: BroadcastReceiver

            fun finish(ok: Boolean, code: String?) {
                if (finished) return
                finished = true
                try { app.unregisterReceiver(receiver) } catch (_: Exception) {}
                if (ok) Log.i(TAG, "[SMS] handed to carrier: ${mask(phone)}")
                else Log.w(TAG, "[SMS] failed: ${mask(phone)} code=$code")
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
            // RECEIVER_EXPORTED is required for the SMS_SENT broadcast that the
            // telephony process delivers through our PendingIntent. The action
            // carries a random UUID and the intent is pinned to this package, so
            // nothing else can aim a result at this receiver.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.registerReceiver(
                    app, receiver, filter, ContextCompat.RECEIVER_EXPORTED
                )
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
            Log.e(TAG, "[SMS] send threw: ${e.javaClass.simpleName}: ${e.message}")
            main.post { onResult(false, "EXCEPTION") }
        }
    }
}
