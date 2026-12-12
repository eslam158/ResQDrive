package com.example.risk_drive.location

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle

interface SpeedChangeListener {
    fun onSpeedUpdated(speedKmh: Float, isVehicleMoving: Boolean)
}

class SpeedTracker(context: Context) : LocationListener {

    companion object {
        // TODO(real system): the vehicle counts as "driving" above this speed.
        // Used only when the speed gate is ON (see kUseSpeedGate in lib/main.dart).
        const val MOVING_SPEED_KMH = 25f
    }

    private val locationManager =
        context.getSystemService(Context.LOCATION_SERVICE) as LocationManager

    var currentSpeedKmh: Float = 0f
        private set
    var isVehicleSpeedConfirmed: Boolean = false
        private set
    var lastLatitude: Double? = null
        private set
    var lastLongitude: Double? = null
        private set

    var isTracking = false
        private set

    val isGpsEnabled: Boolean
        get() = try { locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) } catch (e: Exception) { false }

    private var previousSpeedKmh: Float = 0f
    private var speedChangeListener: SpeedChangeListener? = null

    fun setSpeedChangeListener(listener: SpeedChangeListener) {
        this.speedChangeListener = listener
    }

    /** Caller must have checked ACCESS_FINE_LOCATION. Safe to call twice. */
    @SuppressLint("MissingPermission")
    fun startTracking() {
        if (isTracking || !isGpsEnabled) return
        try {
            // minDistance MUST be 0: with a distance filter Android sends no update while the car
            // is standing still, so the speed would stay at its last driving value (stale speed in
            // the crash event, and the "vehicle stopped -> sensors sleep" branch would never run).
            locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2000L, 0f, this)
            isTracking = true
        } catch (e: SecurityException) {
            isTracking = false
        }
    }

    fun stopTracking() {
        locationManager.removeUpdates(this)
        isTracking = false
    }

    override fun onLocationChanged(location: Location) {
        lastLatitude = location.latitude
        lastLongitude = location.longitude

        if (location.hasSpeed()) {
            previousSpeedKmh = currentSpeedKmh
            currentSpeedKmh = location.speed * 3.6f
            isVehicleSpeedConfirmed = currentSpeedKmh >= MOVING_SPEED_KMH
            speedChangeListener?.onSpeedUpdated(currentSpeedKmh, isVehicleSpeedConfirmed)
        }
    }

    fun calculateSuddenSpeedDrop(): Float {
        val drop = previousSpeedKmh - currentSpeedKmh
        return if (drop > 0) drop else 0f
    }

    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}
}
