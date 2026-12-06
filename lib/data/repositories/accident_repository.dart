import 'dart:async';
import 'dart:math' as math;

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../models/accident.dart';
import '../util/time.dart';
import 'contracts.dart';

/// Public accidents contract (docs/01 §8, docs/04 §1).
///
/// All transitions are compare-and-set: a transition returns `true` only for
/// the caller that actually changed the record. Reads hide tombstones.
abstract interface class AccidentRepository {
  factory AccidentRepository(AppDatabase db, {void Function()? onChanged}) =
      HiveAccidentRepository;

  /// A second crash-like detection within this window is merged into the open
  /// accident and increments `repeatCount` (docs/01 §10).
  static const int cooldownMs = 60 * 1000;

  /// Stores a near-miss/crash/SOS detection. Returns quickly; callers on the
  /// emergency path should use `unawaited(...)`.
  Future<Accident> recordDetected(
    DetectionResult result, {
    String? tripId,
    GpsFix? fix,
  });

  /// Stores a detection reported by the native outbox with a caller-supplied
  /// accident id. Replaying the same outbox line never duplicates an accident.
  Future<Accident> recordFromNative({
    required String id,
    required int detectedAt,
    required EventClass eventClass,
    required double confidence,
    String? tripId,
    double? lat,
    double? lng,
    double? accuracyM,
    double? speedMps,
  });

  /// `detected → countdown`. Returns `false` when another caller moved it.
  Future<bool> markCountdownStarted(String id, int countdownSec);

  /// `detected|countdown → cancelled`. Returns `false` once triggered.
  Future<bool> cancel(String id);

  /// `detected|countdown → alertTriggered`, allowed exactly once.
  Future<bool> markAlertTriggered(String id, TriggerReason reason);

  /// Fills/updates location when a fresher GPS fix arrives.
  Future<void> updateLocation(String id, GpsFix fix);

  /// `alertTriggered → resolved` when the user confirms they are OK.
  Future<void> markResolved(String id);

  /// Marks an old countdown/detected accident as `expired` during recovery.
  Future<bool> markExpired(String id);

  /// Ids of `alertTriggered` accidents that have no initial alert yet.
  List<String> triggeredWithoutInitialAlerts();

  /// A non-deleted accident, or `null`.
  Accident? byId(String id);

  /// All non-deleted accidents, newest first. Near-misses are hidden by
  /// default, matching the History screen.
  List<Accident> all({bool crashOnly = true});

  /// Emits the current list immediately, then after every write.
  Stream<List<Accident>> watchAll({bool crashOnly = true});
}

/// Hive-backed [AccidentRepository].
class HiveAccidentRepository implements AccidentRepository {
  HiveAccidentRepository(this._db, {void Function()? onChanged})
      : _queue = SerialQueue(),
        _onChanged = onChanged;

  /// A second crash-like detection within this window is merged into the open
  /// accident and increments `repeatCount` (docs/01 §10).
  static const int cooldownMs = 60 * 1000;

  final AppDatabase _db;
  final SerialQueue _queue;

  /// Called after every persisted write so the app can request a background
  /// sync. Must never throw into the write path.
  final void Function()? _onChanged;

  Box<Accident> get _box => _db.accidentsBox;

  /// Stores a near-miss/crash/SOS detection. Returns quickly; callers on the
  /// emergency path should use `unawaited(...)`.
  @override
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

      if (_isCrashLikeClass(result.eventClass)) {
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
          _onChanged?.call();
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
      _onChanged?.call();
      return accident;
    });
  }

  /// Stores a detection reported by the native outbox with a caller-supplied
  /// accident id. Existing ids are returned unchanged, so replaying the same
  /// outbox line never duplicates or rewrites an accident.
  @override
  Future<Accident> recordFromNative({
    required String id,
    required int detectedAt,
    required EventClass eventClass,
    required double confidence,
    String? tripId,
    double? lat,
    double? lng,
    double? accuracyM,
    double? speedMps,
  }) {
    if (eventClass == EventClass.unknown) {
      throw ArgumentError.value(eventClass, 'eventClass', 'Unknown event class');
    }

    return _queue.run(() async {
      final existing = _box.get(id);
      if (existing != null) return existing;

      final hasFix = lat != null && lng != null;
      final now = nowMs();
      final isNearMiss = eventClass == EventClass.nearMiss;
      final accident = Accident(
        id: id,
        tripId: tripId,
        detectedAt: detectedAt,
        eventClass: eventClass,
        confidence: confidence.clamp(0.0, 1.0).toDouble(),
        detectionSource: DetectionSource.aiCnn,
        lat: lat,
        lng: lng,
        locationAccuracyM: accuracyM,
        locationTimestamp: hasFix ? detectedAt : null,
        locationSource: hasFix ? LocationSource.lastKnown : LocationSource.none,
        speedMps: speedMps,
        status: isNearMiss
            ? AccidentStatus.loggedOnly
            : AccidentStatus.detected,
        triggerReason: TriggerReason.none,
        alertSummary: AlertSummary.none,
        updatedAt: now,
      );
      await _box.put(accident.id, accident);
      _onChanged?.call();
      return accident;
    });
  }

  /// `detected → countdown`. Returns `false` if another caller already moved
  /// the accident or it is not in `detected`.
  @override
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
      _onChanged?.call();
      return true;
    });
  }

  /// `detected|countdown → cancelled`. Returns `false` once an alert was
  /// triggered (or the accident is already terminal).
  @override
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
      _onChanged?.call();
      return true;
    });
  }

  /// `detected|countdown → alertTriggered`, allowed exactly once.
  @override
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
      _onChanged?.call();
      return true;
    });
  }

  /// Fills/updates location when a fresher GPS fix arrives.
  @override
  Future<void> updateLocation(String id, GpsFix fix) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null || accident.isDeleted) return;
      await _box.put(id, _withFix(accident, fix, nowMs()));
      _onChanged?.call();
    });
  }

  /// `alertTriggered → resolved` when the user confirms they are OK.
  @override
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
      _onChanged?.call();
    });
  }

  /// Marks an old countdown/detected accident as `expired` during recovery.
  /// Returns `false` when the accident already moved or is terminal.
  @override
  Future<bool> markExpired(String id) {
    return _queue.run(() async {
      final accident = _box.get(id);
      if (accident == null || accident.isDeleted) return false;
      if (accident.status != AccidentStatus.detected &&
          accident.status != AccidentStatus.countdown) {
        return false;
      }
      await _box.put(
        id,
        accident.copyWith(
          status: AccidentStatus.expired,
          updatedAt: nowMs(),
        ),
      );
      _onChanged?.call();
      return true;
    });
  }

  /// Ids of `alertTriggered` accidents that have no non-deleted initial alert.
  ///
  /// Recovery uses this as the hand-off list: an accident moved to
  /// `alertTriggered` during recovery still needs the emergency layer to create
  /// its initial alerts. Cancellation/update follow-ups do not count.
  @override
  List<String> triggeredWithoutInitialAlerts() {
    final withInitialAlerts = <String>{};
    for (final alert in _db.alertsBox.values) {
      if (alert.isDeleted || alert.kind != AlertKind.initial) continue;
      withInitialAlerts.add(alert.accidentId);
    }

    final accidents = _box.values
        .where((accident) =>
            !accident.isDeleted &&
            accident.status == AccidentStatus.alertTriggered &&
            !withInitialAlerts.contains(accident.id))
        .toList()
      ..sort((a, b) {
        final byDetected = a.detectedAt.compareTo(b.detectedAt);
        if (byDetected != 0) return byDetected;
        return a.id.compareTo(b.id);
      });
    return List<String>.unmodifiable(accidents.map((accident) => accident.id));
  }

  /// A non-deleted accident, or `null`.
  @override
  Accident? byId(String id) {
    final accident = _box.get(id);
    if (accident == null || accident.isDeleted) return null;
    return accident;
  }

  /// All non-deleted accidents, newest first. By default near-misses are
  /// hidden, matching the History screen.
  @override
  List<Accident> all({bool crashOnly = true}) {
    final accidents = _box.values
        .where((a) => !a.isDeleted && (!crashOnly || a.isCrashLike))
        .toList()
      ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
    return List<Accident>.unmodifiable(accidents);
  }

  /// Emits the current list immediately, then after every write.
  @override
  Stream<List<Accident>> watchAll({bool crashOnly = true}) async* {
    yield all(crashOnly: crashOnly);
    await for (final _ in _box.watch()) {
      yield all(crashOnly: crashOnly);
    }
  }

  /// Finds the newest open crash/SOS accident for the same trip.
  ///
  /// `tripId == null` on both sides is a valid match: without a trip there is
  /// still only one open accident inside the 60 s cooldown, so repeat impacts
  /// must merge instead of creating a second accident.
  Accident? _findCooldownAccident(String? tripId, int now) {
    Accident? newest;
    for (final accident in _box.values) {
      if (accident.isDeleted || accident.tripId != tripId) continue;
      if (!accident.isCrashLike) continue;
      if (_isTerminal(accident.status)) continue;
      if (now - accident.detectedAt > cooldownMs) continue;
      if (newest == null || accident.detectedAt > newest.detectedAt) {
        newest = accident;
      }
    }
    return newest;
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
