import 'package:hive_ce/hive_ce.dart';

import '../enums/enums.dart';
import '../util/ids.dart';
import '../util/time.dart';

part 'accident.g.dart';

const Object _unset = Object();

/// An accident / near-miss / manual SOS (typeId 4, key = UUIDv7).
///
/// Near misses are stored with `status = loggedOnly` and never trigger an
/// alert. Location may be filled later via `updateLocation`.
@HiveType(typeId: 4)
class Accident {
  Accident({
    required this.id,
    this.tripId,
    required this.detectedAt,
    required this.eventClass,
    required this.confidence,
    this.severity = Severity.unknown,
    this.modelName,
    this.modelVersion,
    required this.detectionSource,
    this.peakAccelG,
    this.lat,
    this.lng,
    this.locationAccuracyM,
    this.locationTimestamp,
    this.locationSource = LocationSource.none,
    this.speedMps,
    required this.status,
    this.triggerReason = TriggerReason.none,
    this.countdownSec,
    this.countdownStartedAt,
    this.cancelledAt,
    this.alertTriggeredAt,
    this.resolvedAt,
    this.alertSummary = AlertSummary.none,
    this.repeatCount = 0,
    String? referenceCode,
    int? updatedAt,
    this.deletedAt,
  })  : referenceCode = referenceCode ?? referenceCodeFor(id),
        updatedAt = updatedAt ?? nowMs();

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String? tripId;

  @HiveField(2)
  final int detectedAt;

  @HiveField(3)
  final EventClass eventClass;

  /// 0.0–1.0.
  @HiveField(4)
  final double confidence;

  @HiveField(5)
  final Severity severity;

  @HiveField(6)
  final String? modelName;

  @HiveField(7)
  final String? modelVersion;

  @HiveField(8)
  final DetectionSource detectionSource;

  /// Peak acceleration in g (SI, docs/01 §7).
  @HiveField(9)
  final double? peakAccelG;

  @HiveField(10)
  final double? lat;

  @HiveField(11)
  final double? lng;

  /// Meters.
  @HiveField(12)
  final double? locationAccuracyM;

  @HiveField(13)
  final int? locationTimestamp;

  @HiveField(14)
  final LocationSource locationSource;

  /// Meters per second.
  @HiveField(15)
  final double? speedMps;

  @HiveField(16)
  final AccidentStatus status;

  @HiveField(17)
  final TriggerReason triggerReason;

  /// Copy of the setting at detection time, so history stays accurate.
  @HiveField(18)
  final int? countdownSec;

  @HiveField(19)
  final int? countdownStartedAt;

  @HiveField(20)
  final int? cancelledAt;

  @HiveField(21)
  final int? alertTriggeredAt;

  @HiveField(22)
  final int? resolvedAt;

  @HiveField(23)
  final AlertSummary alertSummary;

  /// Number of extra impacts merged into this accident inside the 60 s cooldown.
  @HiveField(24)
  final int repeatCount;

  /// 4–6 characters from the id, included in every SMS.
  @HiveField(25)
  final String referenceCode;

  /// Sync field. Set by the repository on every write.
  @HiveField(26)
  final int updatedAt;

  /// Tombstone.
  @HiveField(27)
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get isCrashLike =>
      eventClass == EventClass.crash || eventClass == EventClass.manualSos;

  bool get isCountdownActive =>
      status == AccidentStatus.detected || status == AccidentStatus.countdown;

  static String referenceCodeFor(String id) => IdGenerator.referenceCode(id);

  Accident copyWith({
    String? id,
    Object? tripId = _unset,
    int? detectedAt,
    EventClass? eventClass,
    double? confidence,
    Severity? severity,
    Object? modelName = _unset,
    Object? modelVersion = _unset,
    DetectionSource? detectionSource,
    Object? peakAccelG = _unset,
    Object? lat = _unset,
    Object? lng = _unset,
    Object? locationAccuracyM = _unset,
    Object? locationTimestamp = _unset,
    LocationSource? locationSource,
    Object? speedMps = _unset,
    AccidentStatus? status,
    TriggerReason? triggerReason,
    Object? countdownSec = _unset,
    Object? countdownStartedAt = _unset,
    Object? cancelledAt = _unset,
    Object? alertTriggeredAt = _unset,
    Object? resolvedAt = _unset,
    AlertSummary? alertSummary,
    int? repeatCount,
    String? referenceCode,
    int? updatedAt,
    Object? deletedAt = _unset,
  }) =>
      Accident(
        id: id ?? this.id,
        tripId: identical(tripId, _unset) ? this.tripId : tripId as String?,
        detectedAt: detectedAt ?? this.detectedAt,
        eventClass: eventClass ?? this.eventClass,
        confidence: confidence ?? this.confidence,
        severity: severity ?? this.severity,
        modelName: identical(modelName, _unset)
            ? this.modelName
            : modelName as String?,
        modelVersion: identical(modelVersion, _unset)
            ? this.modelVersion
            : modelVersion as String?,
        detectionSource: detectionSource ?? this.detectionSource,
        peakAccelG: identical(peakAccelG, _unset)
            ? this.peakAccelG
            : peakAccelG as double?,
        lat: identical(lat, _unset) ? this.lat : lat as double?,
        lng: identical(lng, _unset) ? this.lng : lng as double?,
        locationAccuracyM: identical(locationAccuracyM, _unset)
            ? this.locationAccuracyM
            : locationAccuracyM as double?,
        locationTimestamp: identical(locationTimestamp, _unset)
            ? this.locationTimestamp
            : locationTimestamp as int?,
        locationSource: locationSource ?? this.locationSource,
        speedMps: identical(speedMps, _unset)
            ? this.speedMps
            : speedMps as double?,
        status: status ?? this.status,
        triggerReason: triggerReason ?? this.triggerReason,
        countdownSec: identical(countdownSec, _unset)
            ? this.countdownSec
            : countdownSec as int?,
        countdownStartedAt: identical(countdownStartedAt, _unset)
            ? this.countdownStartedAt
            : countdownStartedAt as int?,
        cancelledAt: identical(cancelledAt, _unset)
            ? this.cancelledAt
            : cancelledAt as int?,
        alertTriggeredAt: identical(alertTriggeredAt, _unset)
            ? this.alertTriggeredAt
            : alertTriggeredAt as int?,
        resolvedAt: identical(resolvedAt, _unset)
            ? this.resolvedAt
            : resolvedAt as int?,
        alertSummary: alertSummary ?? this.alertSummary,
        repeatCount: repeatCount ?? this.repeatCount,
        referenceCode: referenceCode ?? this.referenceCode,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt:
            identical(deletedAt, _unset) ? this.deletedAt : deletedAt as int?,
      );
}

