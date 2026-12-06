import 'package:geolocator/geolocator.dart';

const double maxReliableAccuracyMeters = 50.0;
const double maxReliableSpeedAccuracyMps = 5.0;

double? speedKphFromMps(double? speedMps) {
  if (speedMps == null || !speedMps.isFinite || speedMps < 0) return null;
  return speedMps * 3.6;
}

double? sanitizeLocationValue(double? value) {
  if (value == null || !value.isFinite || value < 0) return null;
  return value;
}

bool isValidLocationCoordinates(double latitude, double longitude) {
  if (!latitude.isFinite || !longitude.isFinite) return false;
  if (latitude < -90 || latitude > 90) return false;
  if (longitude < -180 || longitude > 180) return false;
  return true;
}

bool isValidLocation(LocationModel location) {
  if (!isValidLocationCoordinates(location.latitude, location.longitude)) {
    return false;
  }
  final accuracy = location.accuracy;
  if (accuracy != null && (!accuracy.isFinite || accuracy < 0)) return false;
  return true;
}

/// A single GPS fix with the extra metadata the emergency flow needs.
class LocationModel {
  const LocationModel({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
    this.speedMps,
    this.speedAccuracyMps,
  });

  final double latitude;
  final double longitude;
  final double? accuracy;
  final DateTime timestamp;
  final double? speedMps;
  final double? speedAccuracyMps;

  double? get speedKph => speedKphFromMps(speedMps);

  bool get hasSpeed => speedMps != null;

  factory LocationModel.fromPosition(Position position) {
    final accuracy = position.hasAccuracy
        ? sanitizeLocationValue(position.accuracy)
        : (position.accuracy > 0
            ? sanitizeLocationValue(position.accuracy)
            : null);
    final reportedSpeed = position.hasSpeed
        ? sanitizeLocationValue(position.speed)
        : (position.speed > 0 ? sanitizeLocationValue(position.speed) : null);
    final speedAccuracy = position.hasSpeedAccuracy
        ? sanitizeLocationValue(position.speedAccuracy)
        : (position.speedAccuracy > 0
            ? sanitizeLocationValue(position.speedAccuracy)
            : null);

    final speedIsUsable = accuracy != null &&
        accuracy <= maxReliableAccuracyMeters &&
        reportedSpeed != null &&
        (speedAccuracy == null ||
            speedAccuracy <= maxReliableSpeedAccuracyMps);

    return LocationModel(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: accuracy,
      timestamp: position.timestamp,
      speedMps: speedIsUsable ? reportedSpeed : null,
      speedAccuracyMps: speedIsUsable ? speedAccuracy : null,
    );
  }
}
