import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../util/time.dart';
import 'log_repository.dart';

/// What one cleanup pass removed.
class CleanupReport {
  const CleanupReport({
    this.skipped = false,
    this.accidentsDeleted = 0,
    this.alertsDeleted = 0,
    this.tripsDeleted = 0,
    this.debugWindowsDeleted = 0,
    this.logsDeleted = 0,
  });

  final bool skipped;
  final int accidentsDeleted;
  final int alertsDeleted;
  final int tripsDeleted;
  final int debugWindowsDeleted;
  final int logsDeleted;

  int get totalDeleted =>
      accidentsDeleted +
      alertsDeleted +
      tripsDeleted +
      debugWindowsDeleted +
      logsDeleted;

  @override
  String toString() => 'CleanupReport(skipped: $skipped, '
      'accidents: $accidentsDeleted, alerts: $alertsDeleted, '
      'trips: $tripsDeleted, debugWindows: $debugWindowsDeleted, '
      'logs: $logsDeleted)';
}

/// Local retention cleanup (docs/01 §12).
///
/// Defaults:
/// * near misses: 90 days, at most 500;
/// * cancelled accidents: 365 days;
/// * trips without an accident: 180 days (trips with an accident are pinned);
/// * logs: 500 / 14 days (delegated to [LogRepository]);
/// * debug windows: 20 / 7 days.
///
/// Safety rules: never delete pending alerts, never delete an active accident,
/// and skip the whole pass while an active accident still has pending alerts.
/// Crash/SOS history is permanent until the user deletes it.
class CleanupService {
  CleanupService(
    AppDatabase db, {
    required LogRepository logs,
    int nearMissMax = 500,
    Duration nearMissAge = const Duration(days: 90),
    Duration cancelledAge = const Duration(days: 365),
    Duration tripAge = const Duration(days: 180),
    int debugWindowMax = 20,
    Duration debugWindowAge = const Duration(days: 7),
    int Function()? clock,
  })  : _db = db,
        _logs = logs,
        _nearMissMax = nearMissMax,
        _nearMissAgeMs = nearMissAge.inMilliseconds,
        _cancelledAgeMs = cancelledAge.inMilliseconds,
        _tripAgeMs = tripAge.inMilliseconds,
        _debugWindowMax = debugWindowMax,
        _debugWindowAgeMs = debugWindowAge.inMilliseconds,
        _clock = clock ?? nowMs,
        _queue = SerialQueue();

  static const String _tag = 'cleanup';

  final AppDatabase _db;
  final LogRepository _logs;
  final int _nearMissMax;
  final int _nearMissAgeMs;
  final int _cancelledAgeMs;
  final int _tripAgeMs;
  final int _debugWindowMax;
  final int _debugWindowAgeMs;
  final int Function() _clock;
  final SerialQueue _queue;

  Future<CleanupReport> run() {
    return _queue.run(() async {
      final now = _clock();
      final accidentsBox = _db.accidentsBox;
      final alertsBox = _db.alertsBox;
      final tripsBox = _db.tripsBoxOrNull;
      final debugBox = _db.debugWindowsBox;

      // Never clean while an emergency is still in flight.
      for (final accident in accidentsBox.values) {
        if (accident.isDeleted) continue;
        if (accident.status != AccidentStatus.detected &&
            accident.status != AccidentStatus.countdown &&
            accident.status != AccidentStatus.alertTriggered) {
          continue;
        }
        final hasPending = alertsBox.values.any((alert) =>
            !alert.isDeleted && alert.accidentId == accident.id && alert.isPending);
        if (hasPending) {
          return const CleanupReport(skipped: true);
        }
      }

      final accidentsToDelete = <String>{};

      final nearMisses = accidentsBox.values
          .where((accident) =>
              !accident.isDeleted &&
              accident.eventClass == EventClass.nearMiss &&
              accident.status == AccidentStatus.loggedOnly)
          .toList()
        ..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
      for (var index = 0; index < nearMisses.length; index++) {
        final accident = nearMisses[index];
        final tooOld = now - accident.detectedAt > _nearMissAgeMs;
        final overLimit = index >= _nearMissMax;
        if (tooOld || overLimit) accidentsToDelete.add(accident.id);
      }

      for (final accident in accidentsBox.values) {
        if (accident.isDeleted) continue;
        if (accident.status != AccidentStatus.cancelled) continue;
        if (now - accident.detectedAt > _cancelledAgeMs) {
          accidentsToDelete.add(accident.id);
        }
      }

      // A pending alert is never deleted, so its accident is kept too.
      accidentsToDelete.removeWhere((id) {
        final accident = accidentsBox.get(id);
        if (accident == null) return true;
        if (accident.status == AccidentStatus.detected ||
            accident.status == AccidentStatus.countdown ||
            accident.status == AccidentStatus.alertTriggered) {
          return true;
        }
        return alertsBox.values.any((alert) =>
            !alert.isDeleted && alert.accidentId == id && alert.isPending);
      });

      final alertIdsToDelete = <dynamic>{};
      for (final id in accidentsToDelete) {
        for (final alert in alertsBox.values) {
          if (alert.isDeleted) continue;
          if (alert.accidentId != id) continue;
          if (alert.isPending) continue;
          alertIdsToDelete.add(alert.id);
        }
      }

      final tripIdsToDelete = <String>{};
      if (tripsBox != null) {
        final pinnedTripIds = accidentsBox.values
            .where((accident) =>
                !accident.isDeleted &&
                !accidentsToDelete.contains(accident.id) &&
                accident.tripId != null)
            .map((accident) => accident.tripId!)
            .toSet();
        for (final trip in tripsBox.values) {
          if (trip.isDeleted || trip.status == TripStatus.active) continue;
          if (pinnedTripIds.contains(trip.id)) continue;
          final endedAt = trip.endedAt ?? trip.startedAt;
          if (now - endedAt > _tripAgeMs) tripIdsToDelete.add(trip.id);
        }
      }

      final debugKeysToDelete = <dynamic>{};
      if (debugBox != null) {
        final windows = <(dynamic, int)>[];
        for (final key in debugBox.keys) {
          final window = await debugBox.get(key);
          if (window != null) windows.add((key, window.capturedAt));
        }
        windows.sort((a, b) => b.$2.compareTo(a.$2));
        for (var index = 0; index < windows.length; index++) {
          final (key, capturedAt) = windows[index];
          final tooOld = now - capturedAt > _debugWindowAgeMs;
          final overLimit = index >= _debugWindowMax;
          if (tooOld || overLimit) debugKeysToDelete.add(key);
        }
      }

      if (alertIdsToDelete.isNotEmpty) {
        await alertsBox.deleteAll(alertIdsToDelete);
      }
      if (accidentsToDelete.isNotEmpty) {
        await accidentsBox.deleteAll(accidentsToDelete);
      }
      if (tripIdsToDelete.isNotEmpty) {
        await tripsBox!.deleteAll(tripIdsToDelete);
      }
      if (debugKeysToDelete.isNotEmpty) {
        await debugBox!.deleteAll(debugKeysToDelete);
      }

      final logsDeleted = await _logs.trim(nowMs: now);

      if (alertIdsToDelete.length > 20) await alertsBox.compact();
      if (accidentsToDelete.length > 20) await accidentsBox.compact();
      if (tripIdsToDelete.length > 20) await tripsBox!.compact();
      if (debugKeysToDelete.length > 20) await debugBox!.compact();

      await _db.meta.setLastCleanupAt(now);

      final report = CleanupReport(
        accidentsDeleted: accidentsToDelete.length,
        alertsDeleted: alertIdsToDelete.length,
        tripsDeleted: tripIdsToDelete.length,
        debugWindowsDeleted: debugKeysToDelete.length,
        logsDeleted: logsDeleted,
      );
      if (report.totalDeleted > 0) {
        await _logs.add(
          _tag,
          'Removed ${report.accidentsDeleted} accidents, '
          '${report.alertsDeleted} alerts, '
          '${report.tripsDeleted} trips, '
          '${report.debugWindowsDeleted} debug windows, '
          '${report.logsDeleted} logs',
        );
      }
      return report;
    });
  }
}
