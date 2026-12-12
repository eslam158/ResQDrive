package com.example.risk_drive.call

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.telecom.TelecomManager
import android.util.Log
import androidx.core.content.ContextCompat

/**
 * Places a real emergency call after the countdown expires.
 *
 * TelecomManager.placeCall() is used first because it does not need a visible
 * Activity: Android 10+ blocks startActivity() from the background, which would
 * silently drop the call when the crash is detected while the app is not on
 * screen. ACTION_CALL is the fallback.
 *
 * Needs the CALL_PHONE runtime permission. Every attempt is logged with the
 * "RESQ" tag.
 */
object PhoneCaller {
    private const val TAG = "RESQ"

    fun hasPermission(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.CALL_PHONE) ==
            PackageManager.PERMISSION_GRANTED

    /** onResult(true, null) when the call was handed to the telecom stack. */
    fun call(context: Context, number: String, onResult: (Boolean, String?) -> Unit) {
        val app = context.applicationContext
        if (!hasPermission(app)) {
            Log.w(TAG, "[CALL] refused: CALL_PHONE not granted")
            onResult(false, "NO_PERMISSION")
            return
        }
        val trimmed = number.trim()
        if (trimmed.isEmpty()) {
            Log.w(TAG, "[CALL] refused: empty number")
            onResult(false, "EMPTY")
            return
        }
        val uri = Uri.fromParts("tel", trimmed, null)

        try {
            val telecom = app.getSystemService(TelecomManager::class.java)
            if (telecom != null) {
                telecom.placeCall(uri, Bundle())
                Log.i(TAG, "[CALL] placed via TelecomManager: $trimmed")
                onResult(true, null)
                return
            }
        } catch (e: Exception) {
            Log.w(TAG, "[CALL] TelecomManager failed (${e.javaClass.simpleName}); trying ACTION_CALL")
        }

        try {
            val intent = Intent(Intent.ACTION_CALL, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            app.startActivity(intent)
            Log.i(TAG, "[CALL] placed via ACTION_CALL: $trimmed")
            onResult(true, null)
        } catch (e: Exception) {
            Log.e(TAG, "[CALL] failed: ${e.javaClass.simpleName}: ${e.message}")
            onResult(false, "EXCEPTION")
        }
    }
}
