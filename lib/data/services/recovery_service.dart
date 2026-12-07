import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../repositories/accident_repository.dart';
import '../repositories/alert_repository.dart';
import '../repositories/trip_repository.dart';
import '../util/time.dart';
import 'log_repository.dart';

/// What one recovery pass changed.
class RecoveryReport {
  const RecoveryReport({
    this.interruptedTrips = 0,
    this.triggeredAccidents = 0,
    this.expiredAccidents = 0,
    this.recoveredAlerts = 0,
    this.refreshedSummaries = 0,
    this.awaitingInitialAlerts = const <String>[],
  });

  final int interruptedTrips;
  final int triggeredAccidents;
  final int expiredAccidents;
  final int recoveredAlerts;
  final int refreshedSummaries;

  /// Accidents moved to `alertTriggered` by this recovery that still have no
  /// initial alerts. The emergency layer must create/send them.
  final List<String> awaitingInitialAlerts;

  bool get changed =>
      interruptedTrips > 0 ||
      triggeredAccidents > 0 ||
      expiredAccidents > 0 ||
      recoveredAlerts > 0;

  @override
  String toString() => 'RecoveryReport(interruptedTrips: $interruptedTrips, '
      'triggeredAccidents: $triggeredAccidents, '
      'expiredAccidents: $expiredAccidents, '
      'recoveredAlerts: $recoveredAlerts, '
      'refreshedSummaries: $refreshedSummaries, '
      'awaitingInitialAlerts: $awaitingInitialAlerts)';
}

/// Rebuilds a consistent emergency state after a crash or reboot (docs/01 §14).
///
/// Steps, in order:
/// 1. active trips → `interrupted` with `endedAt = lastCheckpointAt`;
/// 2. `detected`/`countdown` accidents → trigger the alert when they are
///    younger than 10 minutes, otherwise `expired` (fail-safe decision from
///    docs/01 §14);
/// 3. alerts left in `sending` → resend once (`RESENT_AFTER_CRASH`), then
///    abandon on a second crash;
/// 4. refresh the accident `alertSummary` for every accident touched.
///
/// Alert creation itself stays in the emergency layer; recovery only moves the
/// accident to `alertTriggered` so the sender picks it up.
class RecoveryService {
  RecoveryService(
    AppDatabase db, {
    required TripRepository trips,
    required AccidentRepository accidents,
    required AlertRepository alerts,
    required LogRepository logs,
    int Function()? clock,
    Duration staleCountdown = const Duration(minutes: 10),
  })  : _db = db,
        _trips = trips,
        _accidents = accidents,
        _alerts = alerts,
        _logs = logs,
        _clock = clock ?? nowMs,
        _staleCountdownMs = staleCountdown.inMilliseconds,
        _queue = SerialQueue();

  static const String _tag = 'recovery';

  final AppDatabase _db;
  final TripRepository _trips;
  final AccidentRepository _accidents;
  final AlertRepository _alerts;
  final LogRepository _logs;
  final int Function() _clock;
  final int _staleCountdownMs;
  final SerialQueue _queue;

  Future<RecoveryReport> run() {
    return _queue.run(() async {
      final now = _clock();
      var interruptedTrips = 0;
      var triggered = 0;
      var expired = 0;
      final touchedAccidents = <String>{};
      final triggeredAccidentIds = <String>{};

      final tripsBox = _db.tripsBoxOrNull;
      if (tripsBox != null) {
        for (final trip in tripsBox.values.toList(growable: false)) {
          if (trip.isDeleted || trip.status != TripStatus.active) continue;
          await _trips.markInterrupted(trip.id);
          interruptedTrips++;
        }
      }

      for (final accident in _db.accidentsBox.values.toList(growable: false)) {
        try {
          if (accident.isDeleted) continue;
          if (accident.status != AccidentStatus.detected &&
              accident.status != AccidentStatus.countdown) {
            continue;
          }

          final startedAt = accident.countdownStartedAt ?? accident.detectedAt;
          final ageMs = now - startedAt;
          touchedAccidents.add(accident.id);

          // Deterministic fail-safe:
          // - within stale window: trigger (countdown may have expired while app was dead)
          // - older than stale window: expire (avoid late surprise alerts)
          if (ageMs < _staleCountdownMs) {
            final moved = await _accidents.markAlertTriggered(
              accident.id,
              TriggerReason.recoveryAfterRestart,
            );
            if (moved) {
              triggered++;
              triggeredAccidentIds.add(accident.id);
            }
          } else {
            final moved = await _accidents.markExpired(accident.id);
            if (moved) expired++;
          }
        } catch (e) {
          await _logs.add(_tag, 'Recovery skipped accident ${accident.id}: $e',
              level: LogLevel.error);
        }
      }

      final recoveredAlerts = await _alerts.recoverSending();

      var refreshed = 0;
      for (final accidentId in touchedAccidents) {
        await _alerts.refreshAlertSummary(accidentId);
        refreshed++;
      }

      final awaitingInitialAlerts = triggeredAccidentIds.isEmpty
          ? const <String>[]
          : _accidents
              .triggeredWithoutInitialAlerts()
              .where(triggeredAccidentIds.contains)
              .toList(growable: false);

      final report = RecoveryReport(
        interruptedTrips: interruptedTrips,
        triggeredAccidents: triggered,
        expiredAccidents: expired,
        recoveredAlerts: recoveredAlerts,
        refreshedSummaries: refreshed,
        awaitingInitialAlerts: awaitingInitialAlerts,
      );
      if (report.changed) {
        await _logs.add(
          _tag,
          'Recovered after unclean shutdown: '
          '$interruptedTrips trips interrupted, '
          '$triggered accidents triggered, '
          '$expired accidents expired, '
          '$recoveredAlerts alerts recovered',
          level: LogLevel.warning,
        );
      }
      return report;
    });
  }
}
