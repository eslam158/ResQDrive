package com.example.risk_drive.sensor

import android.content.Context
import android.os.PowerManager
import com.example.risk_drive.math.CoordinateTransformer
import com.example.risk_drive.ml.ModelConfig
import kotlin.math.sqrt

class SensorHub(context: Context, private val onSnapshotGenerated: (SensorSnapshot) -> Unit) {

    private val periodUs = ModelConfig.SENSOR_PERIOD_US

    private val accelerometerSensor = AccelerometerSensor(context, periodUs)
    private val gyroscopeSensor = GyroscopeSensor(context, periodUs)
    private val rotationVectorSensor = RotationVectorSensor(context, periodUs)
    private val barometerSensor = BarometerSensor(context, SENSOR_PERIOD_SLOW_US)

    private val coordinateTransformer = CoordinateTransformer()

    // Without this, the CPU sleeps with the screen off and 100 Hz sensor events stop.
    // Held ONLY while sensors run (= while driving when the speed gate is ON).
    private val wakeLock: PowerManager.WakeLock =
        (context.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "resqdrive:sensors")
            .apply { setReferenceCounted(false) }

    private var lastGx = 0f
    private var lastGy = 0f
    private var lastGz = 0f
    private var lastGyroMag = 0.0
    private var currentPressureHpa = 0f

    var isRunning = false
        private set

    val hasAccelerometer get() = accelerometerSensor.doesSensorExist
    val hasGyroscope get() = gyroscopeSensor.doesSensorExist
    val hasBarometer get() = barometerSensor.doesSensorExist

    fun start() {
        if (isRunning) return
        isRunning = true
        if (!wakeLock.isHeld) wakeLock.acquire()   // released in stop(); freed by Android if the process dies

        if (rotationVectorSensor.doesSensorExist) {
            rotationVectorSensor.setOnSensorValuesChangedListener { values, _ ->
                coordinateTransformer.updateRotationVector(values)
            }
            rotationVectorSensor.startListening()
        }

        if (barometerSensor.doesSensorExist) {
            barometerSensor.setOnSensorValuesChangedListener { values, _ ->
                currentPressureHpa = values[0]
            }
            barometerSensor.startListening()
        }

        if (gyroscopeSensor.doesSensorExist) {
            gyroscopeSensor.setOnSensorValuesChangedListener { values, _ ->
                lastGx = values[0]
                lastGy = values[1]
                lastGz = values[2]
                lastGyroMag = sqrt((lastGx * lastGx + lastGy * lastGy + lastGz * lastGz).toDouble())
            }
            gyroscopeSensor.startListening()
        }

        // The accelerometer drives snapshot generation (latest gyro/pressure are held)
        if (accelerometerSensor.doesSensorExist) {
            accelerometerSensor.setOnSensorValuesChangedListener { values, tsNs ->
                val ax = values[0]
                val ay = values[1]
                val az = values[2]
                val accMagnitude = sqrt((ax * ax + ay * ay + az * az).toDouble())
                val worldAcc = coordinateTransformer.toWorldFrame(ax, ay, az)

                onSnapshotGenerated(
                    SensorSnapshot(
                        timestamp = System.currentTimeMillis(),
                        timestampNs = tsNs,
                        ax = ax, ay = ay, az = az,
                        accMagnitude = accMagnitude,
                        gx = lastGx, gy = lastGy, gz = lastGz,
                        gyroMagnitude = lastGyroMag,
                        worldHorizontalAcc = worldAcc.horizontalMag,
                        worldVerticalAcc = worldAcc.verticalVal,
                        pressureHpa = currentPressureHpa
                    )
                )
            }
            accelerometerSensor.startListening()
        }
    }

    fun stop() {
        if (!isRunning) return
        isRunning = false
        if (wakeLock.isHeld) wakeLock.release()
        accelerometerSensor.stopListening()
        gyroscopeSensor.stopListening()
        rotationVectorSensor.stopListening()
        barometerSensor.stopListening()
    }

    companion object {
        private const val SENSOR_PERIOD_SLOW_US = 200_000 // barometer: 5 Hz is plenty
    }
}
