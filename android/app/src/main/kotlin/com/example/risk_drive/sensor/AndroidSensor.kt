package com.example.risk_drive.sensor

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager

abstract class AndroidSensor(
    context: Context,
    sensorType: Int,
    private val samplingPeriodUs: Int
) : MeasurableSensor(sensorType), SensorEventListener {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    // getDefaultSensor is the reliable existence check (hasSystemFeature is not, e.g. for rotation vector)
    private val sensor: Sensor? = sensorManager.getDefaultSensor(sensorType)

    override val doesSensorExist: Boolean
        get() = sensor != null

    override fun startListening() {
        sensor?.let { sensorManager.registerListener(this, it, samplingPeriodUs) }
    }

    override fun stopListening() {
        sensorManager.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || event.sensor.type != sensorType) return
        // event.values is reused by the system -> clone it
        onSensorValuesChanged?.invoke(event.values.clone(), event.timestamp)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
