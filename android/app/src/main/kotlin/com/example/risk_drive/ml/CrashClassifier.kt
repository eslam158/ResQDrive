package com.example.risk_drive.ml

import android.content.Context
import io.flutter.FlutterInjector
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder

class Prediction(val probabilities: FloatArray) {
    val topIndex: Int = probabilities.indices.maxByOrNull { probabilities[it] } ?: 0
    val label: String get() = ModelConfig.CLASS_LABELS[topIndex]
    val crashProbability: Float get() = probabilities[ModelConfig.CRASH_CLASS_INDEX]
}

/** Thin wrapper around the TFLite interpreter. Call classify() from a background thread. */
class CrashClassifier(private val context: Context) {

    var isReady = false
        private set
    var loadError: String? = null
        private set

    private var interpreter: Interpreter? = null
    private val inputBuffer: ByteBuffer = ByteBuffer
        .allocateDirect(4 * ModelConfig.WINDOW_SIZE * ModelConfig.CHANNELS)
        .order(ByteOrder.nativeOrder())

    init {
        try {
            val bytes = readModelBytes()
            val model = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
            model.put(bytes)
            model.rewind()

            val interp = Interpreter(model, Interpreter.Options().setNumThreads(2))

            val inShape = interp.getInputTensor(0).shape()
            val outShape = interp.getOutputTensor(0).shape()
            val expectedIn = intArrayOf(1, ModelConfig.WINDOW_SIZE, ModelConfig.CHANNELS)
            val expectedOut = intArrayOf(1, ModelConfig.NUM_CLASSES)
            if (!inShape.contentEquals(expectedIn) || !outShape.contentEquals(expectedOut)) {
                interp.close()
                error("Model shape mismatch: in=${inShape.toList()} out=${outShape.toList()}")
            }
            interpreter = interp
            isReady = true
        } catch (e: Throwable) {
            loadError = e.message ?: e.javaClass.simpleName
            isReady = false
        }
    }

    /**
     * The service can run with NO Flutter engine (app closed), so FlutterLoader may be
     * uninitialised. Try it first, then fall back to the fixed flutter_assets path.
     */
    private fun readModelBytes(): ByteArray {
        val keys = listOfNotNull(
            runCatching {
                FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(ModelConfig.ASSET_PATH)
            }.getOrNull(),
            "flutter_assets/${ModelConfig.ASSET_PATH}"
        ).distinct()
        var last: Exception? = null
        for (k in keys) {
            try { return context.assets.open(k).use { it.readBytes() } } catch (e: java.io.IOException) { last = e }
        }
        throw last ?: java.io.IOException("model asset not found")
    }

    /** window = [WINDOW_SIZE * CHANNELS] chronological, channel-last. */
    @Synchronized
    fun classify(window: FloatArray): Prediction? {
        val interp = interpreter ?: return null
        val mean = ModelConfig.NORM_MEAN
        val std = ModelConfig.NORM_STD
        val ch = ModelConfig.CHANNELS

        // same check as the Python preprocessing: NaN / Infinity are rejected
        for (v in window) if (!v.isFinite()) return null

        inputBuffer.rewind()
        for (i in window.indices) {
            var v = window[i]
            if (mean != null && std != null) {
                val c = i % ch
                v = (v - mean[c]) / std[c]
            }
            inputBuffer.putFloat(v)
        }
        inputBuffer.rewind()

        val output = Array(1) { FloatArray(ModelConfig.NUM_CLASSES) }
        interp.run(inputBuffer, output)
        return Prediction(output[0])
    }

    fun close() {
        interpreter?.close()
        interpreter = null
        isReady = false
    }
}
