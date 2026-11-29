import 'dart:async';
import 'dart:math' as math;

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../models/accident.dart';
import '../util/time.dart';
import 'contracts.dart';

/// Owns accidents and their state machine (docs/01 §8, docs/04 §1).
///
/// All transitions are compare-and-set: a transition returns `true` only for
/// the caller that actually changed the record. Reads hide tombstones.
class AccidentRepository {
  AccidentRepository(this._db) : _queue = SerialQueue();

  /// A second crash-like detection within this window is merged into the open
  /// accident and increments `repeatCount` (docs/01 §10).
  static const int cooldownMs = 60 * 1000;

  final AppDatabase _db;
  final SerialQueue _queue;

  Box<Accident> get _box => _db.accidentsBox;

  /// Stores a near-miss/crash/SOS detection. Returns quickly; callers on the
  /// emergency path should use `unawaited(...)`.
  Future<Accident> recordDetected(
    DetectionResult result, {
    String? tripId,
    GpsFix? fix,
  }) {
    if (!result.isStorable) {
      throw ArgumentError.value(
        result.eventClass,
        'result.eventClass',
        'Only nearMiss, crash and manualSos are stored',
      );
    }

    return _queue.run(() async {
      final now = nowMs();

      if (_isCrashLikeClass(result.eventClass) && tripId != null) {
        final existing = _findCooldownAccident(tripId, now);
        if (existing != null) {
          var merged = existing.copyWith(
            repeatCount: existing.repeatCount + 1,
            confidence: math.max(
              existing.confidence,
              result.confidence.clamp(0.0, 1.0).toDouble(),
            ),
            severity: result.severity == Severity.unknown
                ? existing.severity
                : result.severity,
            peakAccelG: _maxNullable(existing.peakAccelG, result.peakAccelG),
            updatedAt: now,
          );
          if (fix != null) {
            merged = _withFix(merged, fix, now);
          }
          await _box.put(merged.id, merged);
          return merged;
        }
      }

      final isNearMiss = result.eventClass == EventClass.nearMiss;
      final accident = Accident(
        id: _db.ids.v7(),
        tripId: tripId,
        detectedAt: now,
        eventClass: result.eventClass,
        confidence: result.confidence.clamp(0.0, 1.0).toDouble(),
        severity: result.severity,
        modelName: result.modelName,
        modelVersion: result.modelVersion,
        detectionSource: result.detectionSource,
        peakAccelG: result.peakAccelG,
        lat: fix?.lat,
        lng: fix?.lng,
        locationAccuracyM: fix?.accuracyM,
        locationTimestamp: fix?.timestampMs,
        locationSource: fix?.source ?? LocationSource.none,
        speedMps: fix?.speedMps,
        status: isNearMiss
            ? AccidentStatus.loggedOnly
            : AccidentStatus.detected,
        triggerReason: TriggerReason.none,
        alertSummary: AlertSummary.none,
        updatedAt: now,
      );
      await _box.put(accident.id, accident);
      return accident;
    });
  }

  /// `detected → countdown`. Returns `false` if another caller already moved
  /// the accident or it is not in `detected`.
  Future<bool> markCountdownStarted(String id, int countdownSec) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null ||
          accident.isDeleted ||
          accident.status != AccidentStatus.detected) {
        return false;
      }
      final now = nowMs();
      await _box.put(
        id,
        accident.copyWith(
          status: AccidentStatus.countdown,
          countdownSec: countdownSec.clamp(5, 30).toInt(),
          countdownStartedAt: now,
          triggerReason: TriggerReason.none,
          updatedAt: now,
        ),
      );
      return true;
    });
  }

  /// `detected|countdown → cancelled`. Returns `false` once an alert was
  /// triggered (or the accident is already terminal).
  Future<bool> cancel(String id) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null || accident.isDeleted) return false;
      if (accident.status != AccidentStatus.detected &&
          accident.status != AccidentStatus.countdown) {
        return false;
      }
      final now = nowMs();
      await _box.put(
        id,
        accident.copyWith(
          status: AccidentStatus.cancelled,
          cancelledAt: now,
          updatedAt: now,
        ),
      );
      return true;
    });
  }

  /// `detected|countdown → alertTriggered`, allowed exactly once.
  Future<bool> markAlertTriggered(String id, TriggerReason reason) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null || accident.isDeleted) return false;
      if (accident.status != AccidentStatus.detected &&
          accident.status != AccidentStatus.countdown) {
        return false;
      }
      final now = nowMs();
      await _box.put(
        id,
        accident.copyWith(
          status: AccidentStatus.alertTriggered,
          alertTriggeredAt: now,
          triggerReason: reason,
          countdownStartedAt: accident.countdownStartedAt ?? now,
          updatedAt: now,
        ),
      );
      return true;
    });
  }

  /// Fills/updates location when a fresher GPS fix arrives.
  Future<void> updateLocation(String id, GpsFix fix) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null || accident.isDeleted) return;
      await _box.put(id, _withFix(accident, fix, nowMs()));
    });
  }

  /// `alertTriggered → resolved` when the user confirms they are OK.
  Future<void> markResolved(String id) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null ||
          accident.isDeleted ||
          accident.status != AccidentStatus.alertTriggered) {
        return;
      }
      final now = nowMs();
      await _box.put(
        id,
        accident.copyWith(
          status: AccidentStatus.resolved,
          resolvedAt: now,
          updatedAt: now,
        ),
      );
    });
  }

  /// A non-deleted accident, or `null`.
  Accident? byId(String id) {
    final accident = _box.get(id);
    if (accident == null || accident.isDeleted) return null;
    return accident;
  }

  /// All non-deleted accidents, newest first. By default near-misses are
  /// hidden, matching the History screen.
  List<Accident> all({bool crashOnly = true}) {
    final accidents = _box.values
        .where((a) => !a.isDeleted && (!crashOnly || a.isCrashLike))
        .toList()
      ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
    return List<Accident>.unmodifiable(accidents);
  }

  /// Emits the current list immediately, then after every write.
  Stream<List<Accident>> watchAll({bool crashOnly = true}) async* {
    yield all(crashOnly: crashOnly);
    await for (final _ in _box.watch()) {
      yield all(crashOnly: crashOnly);
    }
  }

  Accident? _findCooldownAccident(String tripId, int now) {
    for (final accident in _box.values) {
      if (accident.isDeleted || accident.tripId != tripId) continue;
      if (!accident.isCrashLike) continue;
      if (_isTerminal(accident.status)) continue;
      if (now - accident.detectedAt > cooldownMs) continue;
      return accident;
    }
    return null;
  }

  static Accident _withFix(Accident accident, GpsFix fix, int now) =>
      accident.copyWith(
        lat: fix.lat,
        lng: fix.lng,
        locationAccuracyM: fix.accuracyM,
        locationTimestamp: fix.timestampMs,
        locationSource: fix.source,
        speedMps: fix.speedMps ?? accident.speedMps,
        updatedAt: now,
      );

  static bool _isCrashLikeClass(EventClass eventClass) =>
      eventClass == EventClass.crash || eventClass == EventClass.manualSos;

  static bool _isTerminal(AccidentStatus status) =>
      status == AccidentStatus.loggedOnly ||
      status == AccidentStatus.cancelled ||
      status == AccidentStatus.resolved ||
      status == AccidentStatus.expired;

  static double? _maxNullable(double? a, double? b) {
    if (a == null) return b;
    if (b == null) return a;
    return math.max(a, b);
  }
}
