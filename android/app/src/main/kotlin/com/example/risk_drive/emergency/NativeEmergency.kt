package com.example.risk_drive.emergency

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import com.example.risk_drive.MainActivity
import com.example.risk_drive.call.PhoneCaller
import com.example.risk_drive.service.MonitoringHost
import com.example.risk_drive.sms.SmsSender
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

/**
 * Emergency path that works with NO Flutter UI (app swiped away, only the foreground service alive).
 *
 * Dart owns the normal flow (countdown screen -> SMS -> call). When a crash is detected and no
 * Flutter UI is attached, MonitoringController hands the crash to handleCrash() and this object does
 * the same job natively, using the two files Dart already maintains for it (docs/04):
 *
 *   filesDir/emergency_snapshot.json  (Dart -> native)  contacts + settings, rewritten on every change
 *   filesDir/native_outbox.jsonl      (native -> Dart)  one JSON line per event, ingested by
 *                                                       NativeOutboxIngestor the next time the app opens
 *
 * Flow:  accident_detected + countdown_started -> notification with an "I'm OK" button ->
 *        (countdown expires) SMS to every contact + optional 123 call -> alert_sent / alert_failed.
 * "I'm OK" before the countdown ends -> countdown_cancelled and nothing is sent.
 *
 * Main thread only (SmsSender / PhoneCaller call back on main).
 */
object NativeEmergency {
    private const val TAG = "RESQ"
    const val ACTION_IM_OK = "com.example.risk_drive.EMERGENCY_IM_OK"
    private const val CHANNEL_ID = "resq_emergency"
    private const val NOTIF_ID = 1002
    private const val EMERGENCY_NUMBER = "123"
    private const val SNAPSHOT_FILE = "emergency_snapshot.json"
    private const val OUTBOX_FILE = "native_outbox.jsonl"
    private const val RETRY_DELAY_MS = 10_000L
    private const val MAX_NATIVE_ATTEMPTS = 3
    private const val WAKE_LOCK_TIMEOUT_MS = 5 * 60 * 1000L

    private val main = Handler(Looper.getMainLooper())
    private val outboxLock = Any()

    private class Contact(val id: String, val name: String, val phone: String)

    private class Config(
        val countdownSec: Int,
        val autoCall: Boolean,
        val maxAttempts: Int,
        val userName: String?,
        val arabic: Boolean,
        val contacts: List<Contact>
    )

    private class Incident(
        val id: String,
        val config: Config,
        val atMs: Long,
        val lat: Double?,
        val lon: Double?
    ) {
        lateinit var expire: Runnable
        var sending = false
        var sentCount = 0
    }

    private var active: Incident? = null
    private var wakeLock: PowerManager.WakeLock? = null

    val isActive: Boolean get() = active != null

    // ------------------------------------------------------------------ entry points

    /**
     * Returns true when the native path took over (the caller must NOT also send the event to Dart,
     * otherwise the contacts would be messaged twice). Returns false when it cannot help
     * (no snapshot / no contacts) so the caller keeps its old behaviour (buffer for Dart).
     */
    fun handleCrash(context: Context, event: Map<String, Any?>): Boolean {
        val app = context.applicationContext
        if (active != null) {
            Log.w(TAG, "[NATIVE] crash ignored: an emergency is already running")
            return true
        }
        val config = readConfig(app)
        if (config == null || config.contacts.isEmpty()) {
            Log.w(TAG, "[NATIVE] no snapshot / no contacts -> leaving the crash for the Flutter UI")
            return false
        }

        val at = (event["timestamp"] as? Number)?.toLong() ?: System.currentTimeMillis()
        val lat = (event["lat"] as? Number)?.toDouble()?.takeIf { it.isFinite() }
        val lon = (event["lon"] as? Number)?.toDouble()?.takeIf { it.isFinite() }
        val speedKmh = (event["speedKmh"] as? Number)?.toDouble()?.takeIf { it.isFinite() }
        val incident = Incident(UUID.randomUUID().toString(), config, at, lat, lon)
        active = incident
        acquireWakeLock(app)

        val sec = config.countdownSec.coerceIn(5, 30)
        Log.w(TAG, "[NATIVE] crash with no UI: countdown ${sec}s, ${config.contacts.size} contact(s), autoCall=${config.autoCall}")

        appendOutbox(app, JSONObject().apply {
            put("type", "accident_detected")
            put("accidentId", incident.id)
            put("eventClass", "crash")
            put("at", at)
            put("confidence", confidence(event))
            if (lat != null && lon != null) { put("lat", lat); put("lng", lon) }
            if (speedKmh != null) put("speedMps", speedKmh / 3.6)
        })
        appendOutbox(app, JSONObject().apply {
            put("type", "countdown_started")
            put("accidentId", incident.id)
            put("sec", sec)
        })

        showCountdownNotification(app, incident, sec)
        incident.expire = Runnable { sendAlerts(app, incident) }
        main.postDelayed(incident.expire, sec * 1000L)
        return true
    }

    /** "I'm OK" (notification button). Too late once the messages started going out. */
    fun cancel(context: Context) {
        val app = context.applicationContext
        val incident = active ?: return
        if (incident.sending) {
            Log.w(TAG, "[NATIVE] cancel ignored: alerts are already being sent")
            return
        }
        main.removeCallbacks(incident.expire)
        active = null
        Log.i(TAG, "[NATIVE] countdown cancelled by the user")
        appendOutbox(app, JSONObject().apply {
            put("type", "countdown_cancelled")
            put("accidentId", incident.id)
        })
        notificationManager(app).cancel(NOTIF_ID)
        MonitoringHost.peek()?.stopAlarm()
        releaseWakeLock()
    }

    // ------------------------------------------------------------------ sending

    private fun sendAlerts(app: Context, incident: Incident) {
        incident.sending = true
        Log.w(TAG, "[NATIVE] countdown over -> sending alerts")
        showStatusNotification(app, incident, sending = true)
        MonitoringHost.peek()?.stopAlarm()

        if (incident.config.autoCall) {
            PhoneCaller.call(app, EMERGENCY_NUMBER) { ok, code ->
                Log.i(TAG, "[NATIVE] emergency call ok=$ok code=$code")
            }
        }
        val body = buildMessage(incident)
        sendTo(app, incident, body, 0, 1)
    }

    private fun sendTo(app: Context, incident: Incident, body: String, index: Int, attempt: Int) {
        val contacts = incident.config.contacts
        if (index >= contacts.size) {
            finish(app, incident)
            return
        }
        val contact = contacts[index]
        SmsSender.send(app, contact.phone, body) { ok, code ->
            if (ok) {
                incident.sentCount++
                appendOutbox(app, alertEvent("alert_sent", incident, contact, null))
                sendTo(app, incident, body, index + 1, 1)
            } else {
                val retryable = code != "NO_PERMISSION" && code != "EMPTY"
                if (retryable && attempt < incident.config.maxAttempts) {
                    Log.w(TAG, "[NATIVE] SMS attempt $attempt failed ($code) -> retry in ${RETRY_DELAY_MS / 1000}s")
                    main.postDelayed({ sendTo(app, incident, body, index, attempt + 1) }, RETRY_DELAY_MS)
                } else {
                    appendOutbox(app, alertEvent("alert_failed", incident, contact, code ?: "NATIVE_FAILURE"))
                    sendTo(app, incident, body, index + 1, 1)
                }
            }
        }
    }

    private fun finish(app: Context, incident: Incident) {
        Log.w(TAG, "[NATIVE] done: ${incident.sentCount}/${incident.config.contacts.size} contact(s) messaged")
        showStatusNotification(app, incident, sending = false)
        active = null
        releaseWakeLock()
    }

    private fun alertEvent(type: String, incident: Incident, contact: Contact, code: String?) =
        JSONObject().apply {
            put("type", type)
            put("accidentId", incident.id)
            put("contactId", contact.id)
            put("kind", "initial")
            if (code != null) put("code", code)
        }

    // ------------------------------------------------------------------ message

    private fun buildMessage(i: Incident): String {
        val c = i.config
        val ref = i.id.take(8).uppercase(Locale.US)
        val whenTxt = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).format(Date(i.atMs))
        val name = c.userName?.replace(Regex("[\\r\\n]+"), " ")?.trim()?.take(40)?.takeIf { it.isNotEmpty() }
        val hasLoc = i.lat != null && i.lon != null
        val coords = if (hasLoc) String.format(Locale.US, "%.6f,%.6f", i.lat, i.lon) else null
        val sb = StringBuilder()
        if (c.arabic) {
            sb.appendLine("ResQDrive: \u062A\u0646\u0628\u064A\u0647 \u0637\u0648\u0627\u0631\u0626")
            if (name != null) sb.appendLine("\u0627\u0644\u0627\u0633\u0645: $name")
            sb.appendLine("\u0642\u062F \u064A\u0643\u0648\u0646 \u0635\u0627\u062D\u0628 \u0647\u0630\u0627 \u0627\u0644\u0647\u0627\u062A\u0641 \u062A\u0639\u0631\u0636 \u0644\u062D\u0627\u062F\u062B \u0637\u0631\u064A\u0642.")
            sb.appendLine("\u0627\u0644\u0645\u0631\u062C\u0639: $ref")
            sb.appendLine("\u0627\u0644\u0648\u0642\u062A: $whenTxt")
            if (coords != null) {
                sb.appendLine("\u0627\u0644\u0645\u0648\u0642\u0639: $coords")
                sb.appendLine("\u0627\u0644\u062E\u0631\u064A\u0637\u0629: https://maps.google.com/?q=$coords")
            } else {
                sb.appendLine("\u0627\u0644\u0645\u0648\u0642\u0639: \u063A\u064A\u0631 \u0645\u062A\u0627\u062D \u062D\u0627\u0644\u064A\u0627.")
            }
            sb.append("\u064A\u0631\u062C\u0649 \u0627\u0644\u062A\u0648\u0627\u0635\u0644 \u0641\u0648\u0631\u0627 \u0623\u0648 \u0627\u0644\u0627\u062A\u0635\u0627\u0644 \u0628\u062E\u062F\u0645\u0627\u062A \u0627\u0644\u0637\u0648\u0627\u0631\u0626 \u0625\u0630\u0627 \u0623\u0645\u0643\u0646.")
        } else {
            sb.appendLine("ResQDrive emergency alert")
            if (name != null) sb.appendLine("Person: $name")
            sb.appendLine("The owner of this phone may have been in a road accident.")
            sb.appendLine("Ref: $ref")
            sb.appendLine("Time: $whenTxt")
            if (coords != null) {
                sb.appendLine("Location: $coords")
                sb.appendLine("Map: https://maps.google.com/?q=$coords")
            } else {
                sb.appendLine("Location: not available right now.")
            }
            sb.append("Please contact them right away or call emergency services if you can.")
        }
        return sb.toString()
    }

    private fun confidence(event: Map<String, Any?>): Double {
        val direct = (event["crashProbability"] as? Number)?.toDouble()
        if (direct != null) return direct.coerceIn(0.0, 1.0)
        if (event["modelLabel"] == "CRASH") {
            (event["modelCrashProbability"] as? Number)?.toDouble()?.let { return it.coerceIn(0.0, 1.0) }
        }
        return 0.9   // same default Dart uses for a rules-detected crash
    }

    // ------------------------------------------------------------------ files shared with Dart

    private fun readConfig(app: Context): Config? {
        val file = File(app.filesDir, SNAPSHOT_FILE)
        if (!file.exists()) return null
        return try {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            val settings = root.optJSONObject("settings") ?: JSONObject()
            val list = root.optJSONArray("contacts")
            val contacts = ArrayList<Contact>()
            if (list != null) {
                for (n in 0 until list.length()) {
                    val o = list.optJSONObject(n) ?: continue
                    if (o.isNull("phoneE164") || o.isNull("id")) continue
                    val phone = o.optString("phoneE164", "")
                    val id = o.optString("id", "")
                    if (phone.isNotBlank() && id.isNotBlank()) contacts.add(Contact(id, if (o.isNull("name")) "" else o.optString("name", ""), phone))
                }
            }
            Config(
                countdownSec = settings.optInt("countdownSec", 10),
                autoCall = settings.optBoolean("autoCallEmergency", false),
                maxAttempts = settings.optInt("maxRetries", 1).coerceIn(1, MAX_NATIVE_ATTEMPTS),
                userName = if (settings.isNull("userDisplayName")) null else settings.optString("userDisplayName", "").ifBlank { null },
                arabic = settings.optString("languageCode", "ar").lowercase(Locale.US).startsWith("ar"),
                contacts = contacts   // Dart already sorted them by priority
            )
        } catch (e: Exception) {
            Log.e(TAG, "[NATIVE] cannot read $SNAPSHOT_FILE: ${e.message}")
            null
        }
    }

    /** One complete line per call, file closed every time (the Dart side renames the file to hand it over). */
    private fun appendOutbox(app: Context, event: JSONObject) {
        synchronized(outboxLock) {
            try {
                FileOutputStream(File(app.filesDir, OUTBOX_FILE), true).use { out ->
                    out.write((event.toString() + "\n").toByteArray(Charsets.UTF_8))
                    out.fd.sync()
                }
            } catch (e: Exception) {
                Log.e(TAG, "[NATIVE] outbox write failed: ${e.message}")
            }
        }
    }

    // ------------------------------------------------------------------ notification + wake lock

    private fun notificationManager(app: Context) =
        app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(app: Context, arabic: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        notificationManager(app).createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                if (arabic) "\u062A\u0646\u0628\u064A\u0647 \u0627\u0644\u062D\u0648\u0627\u062F\u062B" else "Crash emergency",
                NotificationManager.IMPORTANCE_HIGH
            )
        )
    }

    private fun showCountdownNotification(app: Context, incident: Incident, sec: Int) {
        val ar = incident.config.arabic
        ensureChannel(app, ar)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val ok = PendingIntent.getBroadcast(
            app, 3, Intent(app, EmergencyActionReceiver::class.java).setAction(ACTION_IM_OK), flags
        )
        val open = PendingIntent.getActivity(app, 4, Intent(app, MainActivity::class.java), flags)
        val n = NotificationCompat.Builder(app, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle(if (ar) "\u062A\u0645 \u0627\u0643\u062A\u0634\u0627\u0641 \u062D\u0627\u062F\u062B \u0645\u062D\u062A\u0645\u0644" else "Possible crash detected")
            .setContentText(
                if (ar) "\u0633\u064A\u062A\u0645 \u0625\u0628\u0644\u0627\u063A \u062C\u0647\u0627\u062A \u0627\u0644\u0627\u062A\u0635\u0627\u0644 \u0639\u0646\u062F \u0627\u0646\u062A\u0647\u0627\u0621 \u0627\u0644\u0639\u062F. \u0627\u0636\u063A\u0637 \"\u0623\u0646\u0627 \u0628\u062E\u064A\u0631\" \u0644\u0644\u0625\u0644\u063A\u0627\u0621."
                else "Your contacts will be alerted when the countdown ends. Tap \"I'm OK\" to cancel."
            )
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setWhen(System.currentTimeMillis() + sec * 1000L)
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setContentIntent(open)
            .addAction(0, if (ar) "\u0623\u0646\u0627 \u0628\u062E\u064A\u0631" else "I'm OK", ok)
            .build()
        notificationManager(app).notify(NOTIF_ID, n)
    }

    private fun showStatusNotification(app: Context, incident: Incident, sending: Boolean) {
        val ar = incident.config.arabic
        ensureChannel(app, ar)
        val total = incident.config.contacts.size
        val text = when {
            sending -> if (ar) "\u062C\u0627\u0631\u064A \u0625\u0631\u0633\u0627\u0644 \u0627\u0644\u062A\u0646\u0628\u064A\u0647 \u0644\u062C\u0647\u0627\u062A \u0627\u0644\u0627\u062A\u0635\u0627\u0644..." else "Sending the alert to your contacts..."
            ar -> "\u062A\u0645 \u0625\u0631\u0633\u0627\u0644 \u0627\u0644\u062A\u0646\u0628\u064A\u0647 \u0625\u0644\u0649 ${incident.sentCount} \u0645\u0646 $total"
            else -> "Alert sent to ${incident.sentCount} of $total contact(s)"
        }
        val open = PendingIntent.getActivity(
            app, 4, Intent(app, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val n = NotificationCompat.Builder(app, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle("ResQDrive")
            .setContentText(text)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setOngoing(sending)
            .setAutoCancel(!sending)
            .setContentIntent(open)
            .build()
        notificationManager(app).notify(NOTIF_ID, n)
    }

    /** The countdown uses Handler delays (uptime clock): keep the CPU awake until everything is sent. */
    private fun acquireWakeLock(app: Context) {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = app.getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "resqdrive:emergency").apply {
                setReferenceCounted(false)
                acquire(WAKE_LOCK_TIMEOUT_MS)
            }
        } catch (e: Exception) {
            Log.w(TAG, "[NATIVE] wake lock failed: ${e.message}")
        }
    }

    private fun releaseWakeLock() {
        try { if (wakeLock?.isHeld == true) wakeLock?.release() } catch (_: Exception) {}
        wakeLock = null
    }
}
