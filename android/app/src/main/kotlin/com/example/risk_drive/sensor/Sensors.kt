package com.example.risk_drive.sensor

import android.content.Context
import android.hardware.Sensor

class AccelerometerSensor(context: Context, periodUs: Int) :
    AndroidSensor(context, Sensor.TYPE_ACCELEROMETER, periodUs)

class GyroscopeSensor(context: Context, periodUs: Int) :
    AndroidSensor(context, Sensor.TYPE_GYROSCOPE, periodUs)

// Rotation vector: device orientation (used to rotate acceleration into the world frame)
class RotationVectorSensor(context: Context, periodUs: Int) :
    AndroidSensor(context, Sensor.TYPE_ROTATION_VECTOR, periodUs)

// Barometer: cabin pressure change (optional, many phones don't have it)
class BarometerSensor(context: Context, periodUs: Int) :
    AndroidSensor(context, Sensor.TYPE_PRESSURE, periodUs)
