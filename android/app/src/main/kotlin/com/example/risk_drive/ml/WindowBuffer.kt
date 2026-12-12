package com.example.risk_drive.ml

import com.example.risk_drive.sensor.SensorSnapshot

/**
 * Keeps the last WINDOW_SIZE samples at a FIXED rate (SAMPLE_RATE_HZ) regardless of
 * how often Android delivers sensor events (zero-order hold resampling).
 */
class WindowBuffer(
    private val size: Int = ModelConfig.WINDOW_SIZE,
    private val channels: Int = ModelConfig.CHANNELS
) {
    private val data = FloatArray(size * channels)
    private val row = FloatArray(channels)
    private var writeIndex = 0
    var count = 0
        private set
    private var nextSampleNs = 0L

    val fillRatio: Float get() = count.toFloat() / size

    fun clear() {
        writeIndex = 0
        count = 0
        nextSampleNs = 0L
        data.fill(0f)
    }

    /** Call for every incoming snapshot (any rate). */
    fun onSnapshot(s: SensorSnapshot) {
        val t = s.timestampNs
        if (nextSampleNs == 0L || t - nextSampleNs > 1_000_000_000L) {
            // First sample, or a gap > 1 s (sensors slept and woke up). Old samples are NOT
            // contiguous with the new ones, so drop them: otherwise the model would get
            // stale data spliced to fresh data while fillRatio still says 100%.
            clear()
            nextSampleNs = t
        }
        while (t >= nextSampleNs) {
            ModelConfig.fillChannels(s, row)
            System.arraycopy(row, 0, data, writeIndex * channels, channels)
            writeIndex = (writeIndex + 1) % size
            if (count < size) count++
            nextSampleNs += ModelConfig.SAMPLE_PERIOD_NS
        }
    }

    /** Chronological copy [size * channels]; if not full yet it is zero-padded (side = ModelConfig.PAD_AT_START). */
    fun toOrderedArray(): FloatArray {
        val out = FloatArray(size * channels)
        if (count < size) {
            // data[0 until count] is already chronological while the buffer is not full yet.
            // Padding rows stay all-zero (validity mask = 0).
            val dest = if (ModelConfig.PAD_AT_START) (size - count) * channels else 0
            System.arraycopy(data, 0, out, dest, count * channels)
        } else {
            val tail = (size - writeIndex) * channels
            System.arraycopy(data, writeIndex * channels, out, 0, tail)
            System.arraycopy(data, 0, out, tail, writeIndex * channels)
        }
        return out
    }
}
