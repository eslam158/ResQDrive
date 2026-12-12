package com.example.risk_drive

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import com.example.risk_drive.activity.VehicleActivityMonitor
import com.example.risk_drive.alarm.CrashAlarm
import com.example.risk_drive.bridge.EventBus
import com.example.risk_drive.detector.CrashDetectionListener
import com.example.risk_drive.emergency.NativeEmergency
import com.example.risk_drive.detector.CrashDetector
import com.example.risk_drive.location.SpeedChangeListener
import com.example.risk_drive.location.SpeedTracker
import com.example.risk_drive.ml.CrashClassifier
import com.example.risk_drive.ml.ModelConfig
import com.example.risk_drive.ml.Prediction
import com.example.risk_drive.ml.WindowBuffer
import com.example.risk_drive.sensor.SensorHub
import com.example.risk_drive.sensor.SensorSnapshot
import java.util.concurrent.Executors

/**
 * Owns the whole native pipeline:  sensors -> window -> (rules + model) -> events to Flutter.
 * It has NO dependency on Activity, so a Foreground Service can own an instance later
 * with zero changes to this file.  All calls must happen on the main thread.
 */
class MonitoringController(context: Context) : SpeedChangeListener, CrashDetectionListener {

    // Filter the log with:  adb logcat -s RESQ      (or search "RESQ" in the flutter run terminal)
    private val TAG = "RESQ"
    private companion object {
        const val PROBE_MS = 90_000L        // GPS probe after start (are we already driving?)
        const val EXIT_GRACE_MS = 120_000L  // keep GPS after leaving the vehicle
    }

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    private val speedTracker = SpeedTracker(appContext).also { it.setSpeedChangeListener(this) }
    private val crashDetector = CrashDetector(this)
    private val classifier = CrashClassifier(appContext)
    private val window = WindowBuffer()
    private val sensorHub = SensorHub(appContext) { onSnapshot(it) }
    private val vehicleMonitor = VehicleActivityMonitor(appContext)
    private val alarm = CrashAlarm(appContext)        // flash blink + English voice on crash

    var isMonitoring = false
        private set

    /** true  = sensors only run while GPS speed >= 25 km/h (battery saver, real driving)
     *  false = sensors run all the time (desk testing) */
    private var speedGate = false

    /** true = GPS is only on while Google says IN_VEHICLE (needs Play Services + permission).
     *  false = fallback: GPS runs the whole monitoring session (old behaviour). */
    private var useActivityGate = false
    private var inVehicle = false
    private val gpsOffRunnable = Runnable { maybeStopGps() }
    private var pendingStop = false
    private var lastSensorEventMs = 0L
    private var continuousRunnable: Runnable? = null

    // periodic health stats (printed every 2 s while sensors run)
    private var statStartMs = 0L
    private var statSamples = 0
    private var statMaxHoriz = 0.0
    private var statMaxAcc = 0.0
    private var statMaxGyro = 0.0

    // ---- test bookkeeping (only for readable logs) ----
    private var impactModelLabel: String? = null     // model verdict for the CURRENT impact
    private var impactModelCrashProb = 0f
    private var tImpacts = 0
    private var tRulesCrash = 0
    private var tFalseAlarms = 0
    private var tModelRuns = 0
    private var tModelCrash = 0

    private fun f1(v: Double) = "%.1f".format(v)
    private fun f2(v: Double) = "%.2f".format(v)
    private fun tally() = Log.i(TAG, "[TALLY ] impacts=$tImpacts | rules:CRASH=$tRulesCrash falseAlarm=$tFalseAlarms | " +
        "model runs=$tModelRuns (said CRASH $tModelCrash)")

    init {
        Log.i(TAG, "[SYSTEM] ==================== RESQDRIVE CONTROLLER CREATED ====================")
        Log.i(TAG, "[SYSTEM] model ready=${classifier.isReady} error=${classifier.loadError} | specVerified=${ModelConfig.SPEC_VERIFIED}")
        Log.i(TAG, "[SYSTEM] modelDrivesAlert=${ModelConfig.MODEL_DRIVES_ALERT} (false = alert comes from RULES, model only reports)")
        Log.i(TAG, "[SYSTEM] sensors: acc=${sensorHub.hasAccelerometer} gyro=${sensorHub.hasGyroscope} baro=${sensorHub.hasBarometer}")
        Log.i(TAG, "[SYSTEM] periodic model run every ${ModelConfig.CONTINUOUS_INTERVAL_MS} ms " +
            "(${if (ModelConfig.CONTINUOUS_INTERVAL_MS == 0L) "OFF = normal" else "TEST MODE! set back to 0"})")
    }

    // ------------------------------------------------------------------ control

    fun start(useSpeedGate: Boolean) {
        speedGate = useSpeedGate
        Log.i(TAG, "[SYSTEM] >>> START | speedGate=$useSpeedGate (false = sensors always on) " +
            "| locationPermission=${hasLocationPermission()} | gpsEnabled=${speedTracker.isGpsEnabled}")
        if (isMonitoring) { Log.i(TAG, "[SYSTEM] already monitoring"); emitStatus(); return }
        tImpacts = 0; tRulesCrash = 0; tFalseAlarms = 0; tModelRuns = 0; tModelCrash = 0
        isMonitoring = true
        pendingStop = false
        window.clear()
        alarm.prepare()                               // TTS ready before any crash

        useActivityGate = speedGate && vehicleMonitor.isAvailable
        inVehicle = false
        if (useActivityGate) {
            // We don't know if we are ALREADY in a car (transitions only fire on a change), so
            // run GPS for a short probe; if no driving shows up it is switched off again.
            if (hasLocationPermission()) speedTracker.startTracking()
            main.postDelayed(gpsOffRunnable, PROBE_MS)
            vehicleMonitor.start { ok ->
                if (!ok && isMonitoring) {
                    Log.w(TAG, "[VEHICLE] unavailable -> fallback: GPS stays on")
                    useActivityGate = false
                    main.removeCallbacks(gpsOffRunnable)
                    if (hasLocationPermission()) speedTracker.startTracking()
                    emitStatus()
                }
            }
            Log.i(TAG, "[SYSTEM] activity gate ON: GPS sleeps until IN_VEHICLE")
        } else if (hasLocationPermission()) {
            speedTracker.startTracking()
        }
        if (!speedGate) {
            sensorHub.start()
            Log.i(TAG, "[SYSTEM] sensors STARTED (no speed gate)")
        } else {
            Log.i(TAG, "[SYSTEM] sensors WAIT for speed >= 25 km/h (gate ON)")
        }
        scheduleContinuousClassification()
        emitStatus()
    }

    fun stop() {
        Log.i(TAG, "[SYSTEM] <<< STOP"); tally()
        isMonitoring = false
        pendingStop = false
        main.removeCallbacksAndMessages(null)
        continuousRunnable = null
        vehicleMonitor.stop()
        inVehicle = false
        sensorHub.stop()
        speedTracker.stopTracking()
        alarm.stop()
        emitStatus()
    }

    /** Flutter 'I am OK' button -> silence flash + voice. */
    fun stopAlarm() = alarm.stop()

    fun onPermissionsChanged() {
        Log.i(TAG, "[SYSTEM] permissions changed | location granted=${hasLocationPermission()}")
        if (isMonitoring && hasLocationPermission()) speedTracker.startTracking()
        emitStatus()
    }

    fun release() {
        stop()
        crashDetector.release()
        executor.shutdownNow()
        classifier.close()
        alarm.release()
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(appContext, permission) == PackageManager.PERMISSION_GRANTED

    fun hasLocationPermission() = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)

    // ------------------------------------------------------------------ sensor stream

    private fun onSnapshot(s: SensorSnapshot) {
        crashDetector.processSnapshot(s)
        window.onSnapshot(s)

        // ---- health stats every 2 s: real sensor rate + biggest values seen ----
        if (statStartMs == 0L) statStartMs = s.timestamp
        statSamples++
        if (s.worldHorizontalAcc > statMaxHoriz) statMaxHoriz = s.worldHorizontalAcc
        if (s.accMagnitude > statMaxAcc) statMaxAcc = s.accMagnitude
        if (s.gyroMagnitude > statMaxGyro) statMaxGyro = s.gyroMagnitude
        val dt = s.timestamp - statStartMs
        if (dt >= 2000) {
            val rate = statSamples * 1000.0 / dt
            val rateTxt = if (rate >= 80) "OK" else "TOO LOW (background throttling?)"
            Log.d(TAG, "[SENSORS] ${f1(rate)} Hz ($rateTxt, need 100) | peak horiz=${f1(statMaxHoriz)} (trigger>25) " +
                "| peak |acc|=${f1(statMaxAcc)} | peak |gyro|=${f2(statMaxGyro)} | window ${(window.fillRatio * 100).toInt()}%")
            statStartMs = s.timestamp; statSamples = 0
            statMaxHoriz = 0.0; statMaxAcc = 0.0; statMaxGyro = 0.0
        }

        // live values for the Monitoring screen, throttled to 2 Hz
        if (s.timestamp - lastSensorEventMs >= 500) {
            lastSensorEventMs = s.timestamp
            EventBus.emit(
                mapOf(
                    "type" to "sensor",
                    "ax" to s.ax, "ay" to s.ay, "az" to s.az,
                    "gx" to s.gx, "gy" to s.gy, "gz" to s.gz,
                    "accMagnitude" to s.accMagnitude,
                    "gyroMagnitude" to s.gyroMagnitude,
                    "windowFill" to window.fillRatio
                )
            )
        }
    }

    // ------------------------------------------------------------------ activity gate (IN_VEHICLE)

    /** Called by VehicleTransitionReceiver (main thread). */
    fun onVehicleTransition(entered: Boolean) {
        if (!isMonitoring || !useActivityGate) return
        Log.i(TAG, "[VEHICLE] ${if (entered) "ENTER -> GPS on" else "EXIT -> GPS off in ${EXIT_GRACE_MS / 1000} s"}")
        main.removeCallbacks(gpsOffRunnable)
        inVehicle = entered
        if (entered) {
            if (hasLocationPermission()) speedTracker.startTracking()
        } else {
            main.postDelayed(gpsOffRunnable, EXIT_GRACE_MS)   // grace: red light, parking, crash check
        }
        emitStatus()
    }

    private fun maybeStopGps() {
        if (!isMonitoring || !useActivityGate || inVehicle) return
        if (speedTracker.isVehicleSpeedConfirmed) { main.postDelayed(gpsOffRunnable, EXIT_GRACE_MS); return }
        if (crashDetector.isBusy) { main.postDelayed(gpsOffRunnable, 10_000L); return }
        Log.i(TAG, "[VEHICLE] not driving -> GPS + sensors SLEEP")
        speedTracker.stopTracking()
        sensorHub.stop()            // GPS callbacks were what put the sensors to sleep, so do it here
        emitStatus()
    }

    // ------------------------------------------------------------------ speed (GPS)

    override fun onSpeedUpdated(speedKmh: Float, isVehicleMoving: Boolean) {
        Log.i(TAG, "[GPS   ] ${f1(speedKmh.toDouble())} km/h | moving(>=25)=$isVehicleMoving | gate=$speedGate " +
            "| ${speedTracker.lastLatitude}, ${speedTracker.lastLongitude}")
        EventBus.emit(
            mapOf(
                "type" to "speed",
                "speedKmh" to speedKmh.toDouble(),
                "moving" to isVehicleMoving,
                "lat" to speedTracker.lastLatitude,
                "lon" to speedTracker.lastLongitude
            )
        )
        if (!isMonitoring || !speedGate) return

        if (isVehicleMoving) {
            pendingStop = false
            if (!sensorHub.isRunning) Log.i(TAG, "[SYSTEM] vehicle moving -> sensors WAKE UP")
            sensorHub.start()
        } else if (speedKmh < 10f) {
            // After an impact the car stops -> never cut the sensors during the stillness check
            if (crashDetector.isBusy) {
                pendingStop = true
                Log.w(TAG, "[SYSTEM] stopped but crash check running -> sensors stay ON")
            } else {
                if (sensorHub.isRunning) Log.i(TAG, "[SYSTEM] vehicle stopped -> sensors SLEEP")
                sensorHub.stop()
            }
        }
        emitStatus()
    }

    private fun applyPendingStop() {
        if (pendingStop && speedGate) {
            pendingStop = false
            sensorHub.stop()
            emitStatus()
        }
    }

    // ------------------------------------------------------------------ rule-based detector callbacks

    override fun onImpactTriggered(horizontalImpact: Double) {
        tImpacts++
        impactModelLabel = null; impactModelCrashProb = 0f
        Log.w(TAG, "[IMPACT] ############ #$tImpacts  horizontal=${f1(horizontalImpact)} m/s2 (>25) at ${speedTracker.currentSpeedKmh.toInt()} km/h ############")
        Log.w(TAG, "[IMPACT] rules: watching 4 s for stillness | model: will classify in ${ModelConfig.POST_IMPACT_DELAY_MS / 1000} s")
        EventBus.emit(mapOf("type" to "impact", "horizontalImpact" to horizontalImpact))
        // classify the window after the aftermath has been recorded
        main.postDelayed({ classifyNow("impact") }, ModelConfig.POST_IMPACT_DELAY_MS)
    }

    override fun onMonitoringTick(elapsedMs: Long, snapshot: SensorSnapshot) {
        Log.d(TAG, "[IMPACT]   +${elapsedMs} ms | |acc|=${f1(snapshot.accMagnitude)} |gyro|=${f2(snapshot.gyroMagnitude)} horiz=${f1(snapshot.worldHorizontalAcc)}")
    }

    override fun onCrashConfirmed(avgGyro: Double, avgAccDeviation: Double, pressureDelta: Float) {
        tRulesCrash++
        Log.e(TAG, "[RULES ] CRASH  | phone still after impact | avgGyro=${f2(avgGyro)} (<1.2) avgAccDev=${f2(avgAccDeviation)} (<2.0)")
        decision("RULES=CRASH")
        applyPendingStop()
        if (ModelConfig.MODEL_DRIVES_ALERT) return   // the model's verdict decides instead
        emitCrash("rules", avgGyro, avgAccDeviation, pressureDelta, null)
    }

    override fun onFalseAlarm(reason: String, avgGyro: Double, avgAccDeviation: Double) {
        tFalseAlarms++
        Log.i(TAG, "[RULES ] FALSE ALARM | $reason | avgGyro=${f2(avgGyro)} (need <1.2) avgAccDev=${f2(avgAccDeviation)} (need <2.0)")
        decision("RULES=FALSE ALARM")
        applyPendingStop()
        EventBus.emit(
            mapOf("type" to "falseAlarm", "reason" to reason,
                "avgGyro" to avgGyro, "avgAccDeviation" to avgAccDeviation)
        )
    }

    /** one-line summary: what the rules said vs what the model said for this impact */
    private fun decision(rulesVerdict: String) {
        val m = impactModelLabel
        val modelTxt = if (m == null) "model: no result for this impact"
            else "MODEL=$m (CRASH ${"%.0f".format(impactModelCrashProb * 100)}%)"
        val agree = if (m == null) "?" else {
            val rulesCrash = rulesVerdict.endsWith("CRASH")
            val modelCrash = m == ModelConfig.CLASS_LABELS[ModelConfig.CRASH_CLASS_INDEX]
            if (rulesCrash == modelCrash) "AGREE" else "DISAGREE  <-- look at this one"
        }
        Log.w(TAG, "[RESULT] $rulesVerdict | $modelTxt | $agree")
        tally()
    }

    // ------------------------------------------------------------------ AI model

    private fun scheduleContinuousClassification() {
        val interval = ModelConfig.CONTINUOUS_INTERVAL_MS
        if (interval <= 0) return
        val r = object : Runnable {
            override fun run() {
                if (!isMonitoring) return
                if (sensorHub.isRunning && window.count >= ModelConfig.WINDOW_SIZE) classifyNow("periodic")
                main.postDelayed(this, interval)
            }
        }
        continuousRunnable = r
        main.postDelayed(r, interval)
    }

    private fun classifyNow(reason: String) {
        if (!isMonitoring) return
        if (window.fillRatio < ModelConfig.MIN_WINDOW_FILL) {
            Log.w(TAG, "[MODEL ] skipped | window ${(window.fillRatio * 100).toInt()}% full, needs ${(ModelConfig.MIN_WINDOW_FILL * 100).toInt()}% " +
                "(${ModelConfig.WINDOW_SIZE / ModelConfig.SAMPLE_RATE_HZ} s of data). Rules still protect you.")
            return
        }
        Log.d(TAG, "[MODEL ] running | trigger=$reason | window ${(window.fillRatio * 100).toInt()}% | ready=${classifier.isReady}")
        if (!classifier.isReady) {
            Log.e(TAG, "[MODEL ] NOT READY: ${classifier.loadError}")
            EventBus.emit(mapOf("type" to "modelError", "message" to (classifier.loadError ?: "model not loaded")))
            return
        }
        val data = window.toOrderedArray()          // copy on the main thread
        val fill = window.fillRatio
        executor.execute {
            val result: Prediction? = try { classifier.classify(data) } catch (e: Throwable) { null }
            main.post {
                if (result == null) {
                    Log.e(TAG, "[MODEL ] inference FAILED")
                    EventBus.emit(mapOf("type" to "modelError", "message" to "inference failed"))
                } else {
                    onPrediction(result, fill, reason)
                }
            }
        }
    }

    private fun onPrediction(p: Prediction, fill: Float, reason: String) {
        tModelRuns++
        val crashLabel = ModelConfig.CLASS_LABELS[ModelConfig.CRASH_CLASS_INDEX]
        if (p.label == crashLabel) tModelCrash++
        if (reason == "impact") { impactModelLabel = p.label; impactModelCrashProb = p.crashProbability }
        val probs = ModelConfig.CLASS_LABELS.indices.joinToString("  ") {
            "${ModelConfig.CLASS_LABELS[it]} ${"%3.0f".format(p.probabilities[it] * 100)}%"
        }
        Log.i(TAG, "[MODEL ] >>> ${p.label} <<< | $probs | trigger=$reason" +
            if (reason == "periodic" && p.label == crashLabel) "  (periodic CRASH = no impact seen by rules)" else "")
        EventBus.emit(
            mapOf(
                "type" to "prediction",
                "label" to p.label,
                "probabilities" to p.probabilities.map { it.toDouble() },
                "labels" to ModelConfig.CLASS_LABELS.toList(),
                "windowFill" to fill,
                "trigger" to reason,
                "specVerified" to ModelConfig.SPEC_VERIFIED
            )
        )
        if (ModelConfig.MODEL_DRIVES_ALERT && p.topIndex == ModelConfig.CRASH_CLASS_INDEX &&
            p.crashProbability >= ModelConfig.CRASH_PROBABILITY_THRESHOLD
        ) {
            emitCrash("model", null, null, null, p.crashProbability)
        }
    }

    // ------------------------------------------------------------------ events

    private fun emitCrash(source: String, avgGyro: Double?, avgAccDev: Double?, pressureDelta: Float?, prob: Float?) {
        alarm.start()                                 // flash + voice, works even if the UI is closed
        val event = mapOf<String, Any?>(
                "type" to "crash",
                "source" to source,
                "timestamp" to System.currentTimeMillis(),
                "speedKmh" to speedTracker.currentSpeedKmh.toDouble(),
                "lat" to speedTracker.lastLatitude,
                "lon" to speedTracker.lastLongitude,
                "avgGyro" to avgGyro,
                "avgAccDeviation" to avgAccDev,
                "pressureDelta" to pressureDelta?.toDouble(),
                "crashProbability" to prob?.toDouble(),
                // What the AI said about THIS impact (null when it did not run, e.g. window not full yet).
                // Sent even when the rules raised the alert, so Dart can store/show both opinions.
                "model" to (if (impactModelLabel != null || source == "model") ModelConfig.MODEL_NAME else null),
                "modelLabel" to impactModelLabel,
                "modelCrashProbability" to (if (impactModelLabel != null) impactModelCrashProb.toDouble() else null)
        )

        // No Flutter UI attached (app closed, only this service alive): the countdown + SMS + call used to
        // exist only in Dart, so nobody was messaged. Let the native path do it, and DON'T also send the
        // event to Dart (it would message the contacts a second time when the app opens).
        if (EventBus.sink == null && NativeEmergency.handleCrash(appContext, event)) {
            Log.e(TAG, "[ALERT ] >>> CRASH handled natively (no Flutter UI), source=$source")
            return
        }
        Log.e(TAG, "[ALERT ] >>> CRASH event sent to Flutter (source=$source, ${f1(speedTracker.currentSpeedKmh.toDouble())} km/h)")
        EventBus.emit(event)
    }

    fun emitStatus() {
        EventBus.emit(
            mapOf(
                "type" to "status",
                "monitoring" to isMonitoring,
                "sensorsActive" to sensorHub.isRunning,
                "speedGate" to speedGate,
                "activityGate" to useActivityGate,
                "inVehicle" to inVehicle,
                "hasAccelerometer" to sensorHub.hasAccelerometer,
                "hasGyroscope" to sensorHub.hasGyroscope,
                "hasBarometer" to sensorHub.hasBarometer,
                "locationPermission" to hasLocationPermission(),
                "smsPermission" to hasPermission(Manifest.permission.SEND_SMS),
                "callPermission" to hasPermission(Manifest.permission.CALL_PHONE),
                "activityRecognitionPermission" to (
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    hasPermission(Manifest.permission.ACTIVITY_RECOGNITION)
                ),
                "notificationPermission" to (
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                    hasPermission(Manifest.permission.POST_NOTIFICATIONS)
                ),
                "backgroundLocationPermission" to (
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    hasPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
                ),
                "gpsEnabled" to speedTracker.isGpsEnabled,
                "modelReady" to classifier.isReady,
                "modelError" to classifier.loadError,
                "specVerified" to ModelConfig.SPEC_VERIFIED,
                "modelDrivesAlert" to ModelConfig.MODEL_DRIVES_ALERT
            )
        )
    }
}