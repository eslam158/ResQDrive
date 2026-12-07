import 'package:geolocator/geolocator.dart';

/// Emergency GPS policy (explicit, conservative).
/// - Fresh fix max age: 2 minutes.
/// - Last-known fallback max age: 5 minutes (must be labeled last-known/stale).
/// - Preferred horizontal accuracy: <= 50m.
/// - Hard-reject accuracy: missing/negative/NaN or > 200m for emergency pin.
const double maxReliableAccuracyMeters = 50.0;
const double maxUsableAccuracyMeters = 200.0;
const double maxReliableSpeedAccuracyMps = 5.0;
const Duration maxFreshLocationAge = Duration(minutes: 2);
const Duration maxLastKnownLocationAge = Duration(minutes: 5);
const Duration emergencyLocationTimeout = Duration(seconds: 8);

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
  // (0,0) is a common invalid/default fix and not a plausible crash location.
  if (latitude == 0 && longitude == 0) return false;
  return true;
}

bool isValidLocation(LocationModel location, {Duration? maxAge}) {
  if (!isValidLocationCoordinates(location.latitude, location.longitude)) {
    return false;
  }
  final accuracy = location.accuracy;
  if (accuracy == null || !accuracy.isFinite || accuracy < 0) return false;
  if (accuracy > maxUsableAccuracyMeters) return false;
  final age = location.age;
  if (age == null || age.isNegative) return false;
  if (maxAge != null && age > maxAge) return false;
  return true;
}

String describeLocationQuality(LocationModel? location, {DateTime? now}) {
  if (location == null) return 'Location unavailable.';
  if (!isValidLocationCoordinates(location.latitude, location.longitude)) {
    return 'Location unavailable (invalid coordinates).';
  }
  final age =
      location.age ?? (now ?? DateTime.now()).difference(location.timestamp);
  final ageMin = age.inMinutes;
  final acc = location.accuracy;
  final accText =
      acc == null ? 'unknown accuracy' : '?${acc.toStringAsFixed(0)}m';
  final ageText = ageMin < 1 ? '<1 min old' : '$ageMin min old';
  final quality = (acc != null && acc <= maxReliableAccuracyMeters)
      ? 'approximate'
      : 'low-accuracy';
  switch (location.source) {
    case LocationCaptureStatus.fresh:
      if (age <= maxFreshLocationAge) return 'Fresh GPS ($accText, $ageText).';
      return 'Stale GPS ($quality, $accText, $ageText).';
    case LocationCaptureStatus.lastKnown:
      return 'Last known location ($quality, $accText, $ageText).';
    case LocationCaptureStatus.stale:
      return 'Stale cached location ($quality, $accText, $ageText).';
    case LocationCaptureStatus.timeout:
      return 'Location timed out; using last known location ($quality, $accText, $ageText).';
    case LocationCaptureStatus.permissionDenied:
    case LocationCaptureStatus.permissionPermanentlyDenied:
    case LocationCaptureStatus.serviceDisabled:
    case LocationCaptureStatus.unavailable:
    case LocationCaptureStatus.invalid:
    case LocationCaptureStatus.error:
      return 'Location unavailable ($accText, $ageText).';
  }
}

enum LocationCaptureStatus {
  fresh,
  lastKnown,
  stale,
  unavailable,
  permissionDenied,
  permissionPermanentlyDenied,
  serviceDisabled,
  timeout,
  invalid,
  error,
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
    this.isMocked = false,
    this.source = LocationCaptureStatus.fresh,
    this.capturedAt,
    DateTime? now,
  }) : _now = now;

  final double latitude;
  final double longitude;
  final double? accuracy;
  final DateTime timestamp; // provider timestamp
  final double? speedMps;
  final double? speedAccuracyMps;
  final bool isMocked;
  final LocationCaptureStatus source;
  final DateTime? capturedAt; // when app obtained it
  final DateTime? _now;

  double? get speedKph => speedKphFromMps(speedMps);

  bool get hasSpeed => speedMps != null;

  Duration? get age {
    final ref = _now ?? DateTime.now();
    final diff = ref.difference(timestamp);
    if (diff.isNegative) return Duration.zero;
    return diff;
  }

  bool get isStale {
    final a = age;
    if (a == null) return true;
    return a > const Duration(minutes: 2);
  }

  LocationModel copyWith({
    double? latitude,
    double? longitude,
    double? accuracy,
    DateTime? timestamp,
    double? speedMps,
    double? speedAccuracyMps,
    bool? isMocked,
    LocationCaptureStatus? source,
    DateTime? capturedAt,
    DateTime? now,
  }) {
    return LocationModel(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracy: accuracy ?? this.accuracy,
      timestamp: timestamp ?? this.timestamp,
      speedMps: speedMps ?? this.speedMps,
      speedAccuracyMps: speedAccuracyMps ?? this.speedAccuracyMps,
      isMocked: isMocked ?? this.isMocked,
      source: source ?? this.source,
      capturedAt: capturedAt ?? this.capturedAt,
      now: now ?? _now,
    );
  }

  factory LocationModel.fromPosition(
    Position position, {
    LocationCaptureStatus source = LocationCaptureStatus.fresh,
    DateTime? capturedAt,
    DateTime? now,
  }) {
    final accuracy = position.accuracy.isFinite && position.accuracy >= 0
        ? position.accuracy
        : null;
    final reportedSpeed = sanitizeLocationValue(position.speed);
    final speedAccuracy = sanitizeLocationValue(position.speedAccuracy);

    final speedIsUsable = accuracy != null &&
        accuracy <= maxReliableAccuracyMeters &&
        reportedSpeed != null &&
        (speedAccuracy == null || speedAccuracy <= maxReliableSpeedAccuracyMps);

    return LocationModel(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: accuracy,
      timestamp: position.timestamp,
      speedMps: speedIsUsable ? reportedSpeed : null,
      speedAccuracyMps: speedIsUsable ? speedAccuracy : null,
      isMocked: position.isMocked,
      source: source,
      capturedAt: capturedAt ?? now ?? DateTime.now(),
      now: now,
    );
  }
}
