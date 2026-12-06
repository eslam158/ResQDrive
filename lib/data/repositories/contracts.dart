import '../enums/enums.dart';
import '../models/trip.dart';

/// A GPS fix handed to the data layer by the GPS/Emergency member.
///
/// `source` distinguishes a fresh fix from a last-known one so the accident
/// history never claims more accuracy than it had (docs/03).
class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.timestampMs,
    this.speedMps,
    this.source = LocationSource.fresh,
  });

  final double lat;
  final double lng;
  final double accuracyM;
  final int timestampMs;
  final double? speedMps;
  final LocationSource source;
}

/// One detection result from the AI model (or a manual SOS/test button).
///
/// Only `nearMiss`, `crash` and `manualSos` are storable; `normal` results are
/// filtered by the AI layer before reaching the database.
class DetectionResult {
  const DetectionResult({
    required this.eventClass,
    required this.confidence,
    this.probabilities = const <String, double>{},
    this.modelName,
    this.modelVersion,
    this.windowStartMs,
    this.windowEndMs,
    this.peakAccelG,
    this.severity = Severity.unknown,
    this.detectionSource = DetectionSource.aiCnn,
  });

  final EventClass eventClass;

  /// 0.0–1.0.
  final double confidence;

  /// Optional raw probabilities keyed by `normal`, `nearMiss`, `crash`.
  final Map<String, double> probabilities;

  final String? modelName;
  final String? modelVersion;
  final int? windowStartMs;
  final int? windowEndMs;

  /// Peak acceleration in g (SI, docs/01 §7).
  final double? peakAccelG;

  final Severity severity;
  final DetectionSource detectionSource;

  bool get isStorable =>
      eventClass == EventClass.nearMiss ||
      eventClass == EventClass.crash ||
      eventClass == EventClass.manualSos;
}

/// Cheap history numbers for the History screen (docs/04 §2).
class HistorySummary {
  const HistorySummary({
    required this.tripCount,
    required this.accidentCount,
    this.lastTrip,
  });

  final int tripCount;
  final int accidentCount;
  final Trip? lastTrip;

  int? get lastTripAt => lastTrip?.startedAt;
}
