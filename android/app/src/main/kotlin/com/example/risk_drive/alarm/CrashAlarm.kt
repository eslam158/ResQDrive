package com.example.risk_drive.alarm

import android.content.Context
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.util.Log
import java.util.Locale

/**
 * Local crash alarm: blinks the camera flash and speaks an English sentence.
 * It does NOT touch anything emergency-related (calls / SMS / contacts) - that is someone else's job.
 *
 *  prepare() -> warm up the TextToSpeech engine (so the voice starts instantly on a crash)
 *  start()   -> flash blinking + repeated voice, auto-stops after MAX_DURATION_MS
 *  stop()    -> flash off + silence (called by the "I am OK" button or by the timeout)
 *  release() -> free the TTS engine (called when monitoring stops)
 *
 * Main thread only.
 */
class CrashAlarm(context: Context) {

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())

    private val cameraManager = appContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val torchCameraId: String? = findTorchCameraId()

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var phrase = PHRASE

    private var running = false
    private var torchOn = false

    // ---- one-shot runnables (kept as fields so they can be removed) ----
    private val blinkRunnable = object : Runnable {
        override fun run() {
            if (!running) return
            setTorch(!torchOn)
            main.postDelayed(this, BLINK_INTERVAL_MS)
        }
    }
    private val speakRunnable = object : Runnable {
        override fun run() {
            if (!running) return
            speakNow()
            main.postDelayed(this, SPEAK_REPEAT_MS)
        }
    }
    private val autoStopRunnable = Runnable { stop() }

    val hasFlash get() = torchCameraId != null

    // ------------------------------------------------------------------ lifecycle

    /** Call when monitoring starts. Cheap if already prepared. */
    fun prepare() {
        if (tts != null) return
        tts = TextToSpeech(appContext) { status ->
            val engine = tts
            if (status != TextToSpeech.SUCCESS || engine == null) {
                Log.e(TAG, "[ALARM ] TextToSpeech init failed (status=$status)")
                return@TextToSpeech
            }
            // Arabic phone + Arabic voice installed -> speak Arabic; anything else -> English.
            val arabic = Locale("ar")
            val wantArabic = Locale.getDefault().language == "ar" &&
                engine.isLanguageAvailable(arabic) >= TextToSpeech.LANG_AVAILABLE
            val lang = engine.setLanguage(if (wantArabic) arabic else Locale.US)
            if (lang == TextToSpeech.LANG_MISSING_DATA || lang == TextToSpeech.LANG_NOT_SUPPORTED) {
                Log.e(TAG, "[ALARM ] voice is not installed on this phone (arabic=$wantArabic)")
                return@TextToSpeech
            }
            phrase = if (wantArabic) PHRASE_AR else PHRASE
            // ALARM stream: audible even when the media volume is low
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            ttsReady = true
            Log.i(TAG, "[ALARM ] voice ready")
            if (running) speakNow()      // the crash happened before the engine was ready
        }
    }

    fun start() {
        if (running) return
        Log.w(TAG, "[ALARM ] START flash=${hasFlash} voice=$ttsReady (auto-stop in ${MAX_DURATION_MS / 1000} s)")
        running = true
        prepare()                         // no-op when already prepared
        main.post(blinkRunnable)
        main.post(speakRunnable)
        main.postDelayed(autoStopRunnable, MAX_DURATION_MS)
    }

    fun stop() {
        if (!running && !torchOn) return
        Log.i(TAG, "[ALARM ] STOP")
        running = false
        main.removeCallbacks(blinkRunnable)
        main.removeCallbacks(speakRunnable)
        main.removeCallbacks(autoStopRunnable)
        setTorch(false)
        tts?.stop()
    }

    fun release() {
        stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
    }

    // ------------------------------------------------------------------ internals

    private fun speakNow() {
        val engine = tts ?: return
        if (!ttsReady) return
        engine.speak(phrase, TextToSpeech.QUEUE_FLUSH, null, "resq_crash")
    }

    private fun setTorch(on: Boolean) {
        val id = torchCameraId ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            cameraManager.setTorchMode(id, on)   // needs no CAMERA permission
            torchOn = on
        } catch (e: CameraAccessException) {
            Log.w(TAG, "[ALARM ] torch busy/unavailable: ${e.message}")
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "[ALARM ] torch error: ${e.message}")
        }
    }

    private fun findTorchCameraId(): String? = try {
        cameraManager.cameraIdList.firstOrNull { id ->
            val c = cameraManager.getCameraCharacteristics(id)
            c.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true &&
                c.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        }
    } catch (e: Exception) { null }

    companion object {
        private const val TAG = "RESQ"
        const val PHRASE = "Warning! A crash has been detected."
        // "تحذير! تم اكتشاف حادث." (escaped so the file encoding can never break it)
        const val PHRASE_AR = "\u062A\u062D\u0630\u064A\u0631! \u062A\u0645 \u0627\u0643\u062A\u0634\u0627\u0641 \u062D\u0627\u062F\u062B."
        private const val BLINK_INTERVAL_MS = 250L      // 250 ms on / 250 ms off
        private const val SPEAK_REPEAT_MS = 5000L       // repeat the sentence every 5 s
        // same as the 20 s "Are you OK?" countdown in the Flutter UI
        private const val MAX_DURATION_MS = 20_000L
    }
}
