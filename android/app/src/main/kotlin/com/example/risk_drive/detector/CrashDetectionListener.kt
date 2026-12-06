package com.example.risk_drive.detector

import com.example.risk_drive.sensor.SensorSnapshot

interface CrashDetectionListener {
    fun onImpactTriggered(horizontalImpact: Double)
    fun onMonitoringTick(elapsedMs: Long, snapshot: SensorSnapshot)
    fun onCrashConfirmed(avgGyro: Double, avgAccDeviation: Double, pressureDelta: Float)
    fun onFalseAlarm(reason: String, avgGyro: Double, avgAccDeviation: Double)
}