package com.example.risk_drive

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.example.risk_drive.call.PhoneCaller
import com.example.risk_drive.bridge.EventBus
import com.example.risk_drive.service.MonitoringHost
import com.example.risk_drive.service.MonitoringService
import com.example.risk_drive.sms.SmsSender
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The Activity is now ONLY a remote control. The real work (sensors, GPS, model, alarm)
 * lives in MonitoringService / MonitoringHost, so it keeps running when this Activity is gone.
 */
class MainActivity : FlutterActivity() {

    private var pendingPermissionResult: MethodChannel.Result? = null

    // Always fetch it fresh: the service may have released the old instance.
    private fun controller(): MonitoringController = MonitoringHost.get(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // ---- commands: Flutter -> Kotlin ----
        MethodChannel(messenger, CONTROL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val gate = call.argument<Boolean>("speedGate") ?: false
                    MonitoringService.start(this, gate)      // the service starts the controller
                    result.success(null)
                }
                "stop" -> {
                    MonitoringService.stop(this)             // service onDestroy stops everything
                    result.success(null)
                }
                "status" -> {
                    controller().emitStatus()
                    result.success(null)
                }
                "stopAlarm" -> {                              // "I am OK" -> flash + voice off
                    MonitoringHost.peek()?.stopAlarm()
                    result.success(null)
                }
                "requestPermissions" -> {
                    val missing = requiredPermissions().filter {
                        ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
                    }
                    if (missing.isEmpty()) {
                        result.success(permissionSummary())
                    } else if (pendingPermissionResult != null) {
                        result.error("BUSY", "A permission request is already running", null)
                    } else {
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(this, missing.toTypedArray(), PERMISSION_REQUEST)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ---- SMS: Flutter -> Kotlin ----
        MethodChannel(messenger, SMS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(SmsSender.hasPermission(this))
                "send" -> {
                    val phone = call.argument<String>("phone") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    SmsSender.send(this, phone, body) { ok, code ->
                        result.success(mapOf("ok" to ok, "code" to code))
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ---- Emergency call: Flutter -> Kotlin ----
        MethodChannel(messenger, CALL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(PhoneCaller.hasPermission(this))
                "call" -> {
                    val number = call.argument<String>("number") ?: ""
                    PhoneCaller.call(this, number) { ok, code ->
                        result.success(mapOf("ok" to ok, "code" to code))
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ---- events: Kotlin -> Flutter ----
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                EventBus.attach(events)          // replays a crash that arrived with no UI attached
                controller().emitStatus()
            }

            override fun onCancel(arguments: Any?) {
                EventBus.detach()
            }
        })
    }


    /** Reports each permission separately because SMS/call are optional features. */
    private fun permissionSummary(): Map<String, Boolean> {
        fun granted(permission: String): Boolean =
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

        return mapOf(
            // The native GPS speed tracker currently requires precise location.
            "location" to granted(Manifest.permission.ACCESS_FINE_LOCATION),
            "sms" to granted(Manifest.permission.SEND_SMS),
            "call" to granted(Manifest.permission.CALL_PHONE),
            "activityRecognition" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                granted(Manifest.permission.ACTIVITY_RECOGNITION)),
            "notifications" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                granted(Manifest.permission.POST_NOTIFICATIONS))
        )
    }

    /** Location (needed by the service) + notification (Android 13+, so the user can see/stop it). */
    private fun requiredPermissions(): List<String> {
        val list = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
        list += Manifest.permission.SEND_SMS   // optional: without it alerts fall back to the SMS composer
        list += Manifest.permission.CALL_PHONE // optional: without it a crash sends SMS only
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            list += Manifest.permission.ACTIVITY_RECOGNITION   // lets Google tell us "IN_VEHICLE"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            list += Manifest.permission.POST_NOTIFICATIONS
        }
        return list
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST) {
            pendingPermissionResult?.success(permissionSummary())
            pendingPermissionResult = null
            controller().onPermissionsChanged()
        }
    }

    override fun onDestroy() {
        // Do NOT release the controller here: the foreground service owns it now.
        EventBus.detach()
        super.onDestroy()
    }

    companion object {
        const val CONTROL_CHANNEL = "resqdrive/control"
        const val EVENT_CHANNEL = "resqdrive/events"
        const val SMS_CHANNEL = "resqdrive/sms"
        const val CALL_CHANNEL = "resqdrive/call"
        private const val PERMISSION_REQUEST = 1001
    }
}
