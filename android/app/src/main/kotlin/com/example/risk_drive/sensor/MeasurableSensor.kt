package com.example.risk_drive.sensor

abstract class MeasurableSensor(
    protected val sensorType: Int
) {
    /** (values, eventTimestampNs). Timestamp is SensorEvent.timestamp (elapsedRealtime clock). */
    protected var onSensorValuesChanged: ((FloatArray, Long) -> Unit)? = null

    abstract val doesSensorExist: Boolean

    abstract fun startListening()
    abstract fun stopListening()

    fun setOnSensorValuesChangedListener(listener: (FloatArray, Long) -> Unit) {
        onSensorValuesChanged = listener
    }
}
