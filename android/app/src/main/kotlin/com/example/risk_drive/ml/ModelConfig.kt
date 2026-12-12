package com.example.risk_drive.ml

import com.example.risk_drive.sensor.SensorSnapshot

/**
 * SINGLE PLACE that describes what the TFLite model expects.
 *
 * Verified from the .tflite file itself:
 *   input  = float32 [1, 1600, 9]
 *   output = float32 [1, 3]
 *
 * Verified from resqdrive_v6_10_preprocessing.py (AI teammate):
 *   - NO normalization: the CNN gets the raw window as float32
 *   - class order of the output = ["crash", "near_miss", "normal_driving"]
 *   - channels 6 and 7 are the acceleration and gyroscope (magnitude) channels
 *
 * Verified from the AI teammate's message (training spec):
 *   - 100 Hz accelerometer + gyroscope, window = 1600 steps = 16 seconds
 *   - channels: ax, ay, az, gx, gy, gz, |acc|, |gyro|, validity mask (1 = real reading, 0 = padding)
 *   - GPS speed is NOT used by the model
 *
 *   - units: accelerometer in g, gyroscope in deg/s
 *   - padding: zeros at the END of a short window (validity mask = 0 there)
 *
 * STILL NOT KNOWN (ask the AI teammate):
 *   where the crash sits inside the 16 s window (affects accuracy, not the input format).
 */
object ModelConfig {

    const val ASSET_PATH = "assets/models/cnn_v6_10.tflite"   // declared in pubspec.yaml
    const val MODEL_NAME = "cnn_v6_10"

    // ---- verified from the file ----
    const val WINDOW_SIZE = 1600
    const val CHANNELS = 9
    const val NUM_CLASSES = 3

    // VERIFIED: trained at 100 Hz (1600 steps = 16 s)
    const val SAMPLE_RATE_HZ = 100

    // VERIFIED (preprocessing.py: CLASS_NAMES) - order of the 3 output probabilities
    val CLASS_LABELS = arrayOf("CRASH", "NEAR_MISS", "NORMAL")
    const val CRASH_CLASS_INDEX = 0

    // VERIFIED: the model gets the raw values, no normalization.
    val NORM_MEAN: FloatArray? = null
    val NORM_STD: FloatArray? = null

    // VERIFIED units used in training: acc in g, gyro in deg/s.
    // Android gives acc in m/s2 and gyro in rad/s, so we convert.
    const val ACC_SCALE = 1f / 9.80665f
    const val GYRO_SCALE = 57.29578f

    // VERIFIED (AI teammate): when fewer than 1600 samples exist, the zeros go at the END of the window.
    //   true  = zeros at the START (real data at the end)   false = zeros at the END
    const val PAD_AT_START = false

    // VERIFIED channel order: ax, ay, az, gx, gy, gz, |acc|, |gyro|, validity mask
    // (raw device axes, as Android reports them; magnitudes computed from the scaled values)
    fun fillChannels(s: SensorSnapshot, out: FloatArray) {
        val ax = s.ax * ACC_SCALE
        val ay = s.ay * ACC_SCALE
        val az = s.az * ACC_SCALE
        val gx = s.gx * GYRO_SCALE
        val gy = s.gy * GYRO_SCALE
        val gz = s.gz * GYRO_SCALE
        out[0] = ax
        out[1] = ay
        out[2] = az
        out[3] = gx
        out[4] = gy
        out[5] = gz
        out[6] = kotlin.math.sqrt(ax * ax + ay * ay + az * az)
        out[7] = kotlin.math.sqrt(gx * gx + gy * gy + gz * gz)
        out[8] = 1f   // validity mask: 1 = real reading (padding rows stay all-zero, so mask = 0)
    }

    // true = the INPUT FORMAT (rate, channels, units, class order, no normalization) is verified.
    // Crash alignment inside the window is still unconfirmed, and the model has not been
    // tested on real driving data yet -> keep MODEL_DRIVES_ALERT = false until it is.
    const val SPEC_VERIFIED = true

    // ---- how the app uses the model ----

    /** false: the alert is raised by the rule-based detector; the model only reports. true: model decides. */
    const val MODEL_DRIVES_ALERT = false
    const val CRASH_PROBABILITY_THRESHOLD = 0.5f

    /** The model needs a FULL window (1600 samples). A partly filled window is zero-padded = garbage. */
    const val MIN_WINDOW_FILL = 1.0f

    /**
     * After an impact trigger, wait this long before classifying, so the 16 s window ENDS this long after the impact.
     * AI teammate: in the training data the crash sits at about 13.95 s of the 16 s window (approximate,
     * there is no fixed value) -> about 2 s of aftermath after the impact.
     */
    const val POST_IMPACT_DELAY_MS = 2000L

    /**
     * >0: also classify every N ms while monitoring (for NEAR_MISS detection). 0 = only after impact.
     *
     * TODO !!!! TEST VALUE: while testing you may set 5000L to see the model run every 5 s.
     * TODO !!!! BEFORE REAL USE / DELIVERY: set it BACK TO 0L (otherwise battery drain + false readings).
     */
    const val CONTINUOUS_INTERVAL_MS = 0L   // 0 = OFF (model runs only after an impact). Was 5000L test value: big battery drain

    // ---- derived ----
    const val SENSOR_PERIOD_US = 1_000_000 / SAMPLE_RATE_HZ
    const val SAMPLE_PERIOD_NS = 1_000_000_000L / SAMPLE_RATE_HZ
}