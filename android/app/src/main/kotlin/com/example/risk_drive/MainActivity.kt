package com.example.risk_drive

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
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
    private var pendingSinglePermission: String? = null

    // Always fetch it fresh: the service may have released the old instance.
    private fun controller(): MonitoringController = MonitoringHost.get(this)

    /**
     * Re-send the status without leaving a controller behind. When the service is not running,
     * MonitoringHost.get() would create a controller (TFLite model + TTS + thread pool) that nobody
     * ever releases, so it is released again right after the status went out.
     */
    private fun emitStatusOnly() {
        val c = controller()
        c.emitStatus()
        if (!c.isMonitoring) MonitoringHost.release()
    }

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
                    emitStatusOnly()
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
                    if (pendingPermissionResult != null) {
                        result.error("BUSY", "A permission request is already running", null)
                    } else if (missing.isEmpty()) {
                        if (needsBackgroundLocation()) {
                            pendingPermissionResult = result
                            requestBackgroundLocation()
                        } else {
                            result.success(allRequestedPermissionsGranted())
                        }
                    } else {
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(this, missing.toTypedArray(), PERMISSION_REQUEST)
                    }
                }
                // Current state of every permission the UI lists (no dialog).
                "permissionStatus" -> result.success(permissionStatus())
                // Ask for ONE permission (by key). Result = granted afterwards.
                "requestPermission" -> {
                    val perm = permissionForKey(call.argument<String>("key") ?: "")
                    if (perm == null) {
                        result.success(false)
                    } else if (ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED) {
                        result.success(true)
                    } else if (pendingPermissionResult != null) {
                        result.error("BUSY", "A permission request is already running", null)
                    } else {
                        pendingPermissionResult = result
                        pendingSinglePermission = perm
                        ActivityCompat.requestPermissions(this, arrayOf(perm), PERMISSION_REQUEST_SINGLE)
                    }
                }
                // Used when a permission was denied for good (Android no longer shows the dialog).
                "openAppSettings" -> {
                    startActivity(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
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
                emitStatusOnly()
            }

            override fun onCancel(arguments: Any?) {
                EventBus.detach()
            }
        })
    }

    private fun allRequestedPermissionsGranted(): Boolean =
        requiredPermissions().all { permission ->
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED
        }

    /** Foreground location + optional alert/vehicle/notification permissions. */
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
            // Android 11+ refuses to show "Allow all the time" together with the foreground
            // permissions: it must be asked in a second, separate request.
            if (needsBackgroundLocation()) {
                requestBackgroundLocation()
                return
            }
            finishPermissionRequest()
        } else if (requestCode == PERMISSION_REQUEST_BACKGROUND) {
            finishPermissionRequest()
        } else if (requestCode == PERMISSION_REQUEST_SINGLE) {
            val perm = pendingSinglePermission
            pendingSinglePermission = null
            pendingPermissionResult?.success(
                perm != null &&
                    ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED
            )
            pendingPermissionResult = null
            MonitoringHost.peek()?.onPermissionsChanged()
        }
    }

    private fun finishPermissionRequest() {
        pendingPermissionResult?.success(allRequestedPermissionsGranted())
        pendingPermissionResult = null
        // Only a RUNNING controller needs to react; do not create one just for this.
        MonitoringHost.peek()?.onPermissionsChanged() ?: emitStatusOnly()
    }

    /** Background location is asked after fine location is granted (Android 10 and lower: not needed here). */
    private fun needsBackgroundLocation(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_BACKGROUND_LOCATION) !=
            PackageManager.PERMISSION_GRANTED

    private fun requestBackgroundLocation() {
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
            PERMISSION_REQUEST_BACKGROUND
        )
    }

    private fun permissionStatus(): Map<String, Boolean> {
        fun has(p: String) = ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED
        return mapOf(
            "location" to has(Manifest.permission.ACCESS_FINE_LOCATION),
            "backgroundLocation" to (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    has(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
            ),
            "activityRecognition" to (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    has(Manifest.permission.ACTIVITY_RECOGNITION)
            ),
            "notifications" to (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                    has(Manifest.permission.POST_NOTIFICATIONS)
            ),
            "call" to has(Manifest.permission.CALL_PHONE)
        )
    }

    private fun permissionForKey(key: String): String? = when (key) {
        "location" -> Manifest.permission.ACCESS_FINE_LOCATION
        "backgroundLocation" ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Manifest.permission.ACCESS_BACKGROUND_LOCATION else null
        "activityRecognition" ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Manifest.permission.ACTIVITY_RECOGNITION else null
        "notifications" ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.POST_NOTIFICATIONS else null
        "call" -> Manifest.permission.CALL_PHONE
        else -> null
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
        private const val PERMISSION_REQUEST_BACKGROUND = 1002
        private const val PERMISSION_REQUEST_SINGLE = 1003
    }
}
