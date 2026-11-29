import 'dart:async';

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../db/storage_keys.dart';
import '../enums/enums.dart';
import '../models/accident.dart';
import '../models/app_settings.dart';
import '../models/emergency_alert.dart';
import '../models/emergency_contact.dart';
import '../util/backoff.dart';
import '../util/time.dart';

/// Owns alerts and acts as the pending-send queue (docs/01 §9, docs/04 §1).
///
/// There is deliberately no `pendingAlertsBox`: an alert is pending when its
/// own `status` is `queued`, `sending` or `failed` (docs/01 §6).
///
/// * Alert ids are deterministic, so `createForAccident` is idempotent.
/// * `claimForSending` is a compare-and-set and has exactly one winner.
/// * Every write goes through one [SerialQueue] and refreshes `updatedAt`.
/// * Reads hide tombstones (`deletedAt != null`).
class AlertRepository {
  AlertRepository(this._db, {Backoff? backoff})
      : _backoff = backoff ?? Backoff.alerts,
        _queue = SerialQueue();

  static const AlertChannel _channel = AlertChannel.sms;
  static const AlertKind _kind = AlertKind.initial;

  final AppDatabase _db;
  final Backoff _backoff;
  final SerialQueue _queue;

  Box<EmergencyAlert> get _box => _db.alertsBox;

  /// Creates one queued SMS/initial alert per active contact using
  /// deterministic keys.
  ///
  /// Existing keys are skipped, so calling this twice for the same accident
  /// never duplicates an alert. Near-miss accidents never create alerts.
  Future<List<EmergencyAlert>> createForAccident(
    Accident accident,
    List<EmergencyContact> contacts,
    String message,
  ) {
    return _queue.run(() async {
      if (accident.isDeleted || !accident.isCrashLike) {
        return const <EmergencyAlert>[];
      }

      final now = nowMs();
      final seenPhones = <String>{};
      final recipients = contacts
          .where((c) =>
              !c.isDeleted &&
              c.isActive &&
              c.phoneE164.isNotEmpty &&
              seenPhones.add(c.phoneE164))
          .toList()
        ..sort((a, b) {
          final byPriority = a.priority.compareTo(b.priority);
          if (byPriority != 0) return byPriority;
          return a.createdAt.compareTo(b.createdAt);
        });

      final created = <String, EmergencyAlert>{};
      for (final contact in recipients) {
        final id = EmergencyAlert.buildId(
          accidentId: accident.id,
          contactId: contact.id,
          channel: _channel,
          kind: _kind,
        );
        // A deterministic key is the anti-duplicate lock. A tombstoned key is
        // not resurrected either.
        if (_box.containsKey(id)) continue;

        created[id] = EmergencyAlert(
          id: id,
          accidentId: accident.id,
          contactId: contact.id,
          contactNameSnapshot: contact.name,
          phoneSnapshot: contact.phoneE164,
          channel: _channel,
          kind: _kind,
          message: message,
          status: AlertStatus.queued,
          createdAt: now,
          updatedAt: now,
        );
      }

      if (created.isNotEmpty) {
        await _box.putAll(created);
      }
      await _refreshSummary(accident.id, now);
      return List<EmergencyAlert>.unmodifiable(created.values);
    });
  }

  /// Atomically moves a `queued` alert, or a `failed` alert whose backoff has
  /// elapsed, to `sending`. Exactly one concurrent caller wins.
  ///
  /// Alerts older than 60 minutes or with no attempts left are abandoned
  /// instead, so a stale alert is never sent from a phone that was off.
  Future<bool> claimForSending(String alertId) {
    return _queue.run(() async {
      final alert = _box.get(alertId);
      if (alert == null || alert.isDeleted) return false;

      final now = nowMs();
      if (_backoff.isExhausted(
        alert.retryCount,
        createdAtMs: alert.createdAt,
        nowMs: now,
        maxAttempts: _maxRetries,
      )) {
        await _box.put(
          alertId,
          alert.copyWith(
            status: AlertStatus.abandoned,
            nextRetryAt: null,
            errorCode: 'RETRIES_EXHAUSTED',
            updatedAt: now,
          ),
        );
        await _refreshSummary(alert.accidentId, now);
        return false;
      }

      final claimable = switch (alert.status) {
        AlertStatus.queued => true,
        AlertStatus.failed =>
          alert.nextRetryAt == null || alert.nextRetryAt! <= now,
        _ => false,
      };
      if (!claimable) return false;

      await _box.put(
        alertId,
        alert.copyWith(
          status: AlertStatus.sending,
          nextRetryAt: null,
          lastAttemptAt: now,
          updatedAt: now,
        ),
      );
      return true;
    });
  }

  /// Records that the phone handed the message to the network.
  Future<void> markSent(String id) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status == AlertStatus.cancelled ||
          alert.status == AlertStatus.abandoned) {
        return;
      }
      if (alert.status == AlertStatus.delivered ||
          alert.status == AlertStatus.sentToCarrier) {
        return;
      }
      final now = nowMs();
      await _box.put(
        id,
        alert.copyWith(
          status: AlertStatus.sentToCarrier,
          sentAt: alert.sentAt ?? now,
          nextRetryAt: null,
          errorCode: null,
          errorMessage: null,
          updatedAt: now,
        ),
      );
      await _refreshSummary(alert.accidentId, now);
    });
  }

  /// Records a delivery report. Only `delivered` promises actual delivery.
  Future<void> markDelivered(String id) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status == AlertStatus.cancelled ||
          alert.status == AlertStatus.abandoned ||
          alert.status == AlertStatus.delivered) {
        return;
      }
      final now = nowMs();
      await _box.put(
        id,
        alert.copyWith(
          status: AlertStatus.delivered,
          sentAt: alert.sentAt ?? now,
          deliveredAt: now,
          nextRetryAt: null,
          errorCode: null,
          errorMessage: null,
          updatedAt: now,
        ),
      );
      await _refreshSummary(alert.accidentId, now);
    });
  }

  /// Records a failed attempt and schedules the next retry with backoff.
  ///
  /// Only an alert currently in `sending` is accepted, so a duplicated failure
  /// callback cannot inflate `retryCount`. When retries are exhausted (max
  /// attempts or 60 minutes after creation) the alert becomes `abandoned`.
  Future<void> markFailed(
    String id, {
    required String code,
    String? message,
  }) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status != AlertStatus.sending) return;

      final now = nowMs();
      final retryCount = alert.retryCount + 1;
      final exhausted = _backoff.isExhausted(
        retryCount,
        createdAtMs: alert.createdAt,
        nowMs: now,
        maxAttempts: _maxRetries,
      );

      final next = exhausted
          ? alert.copyWith(
              status: AlertStatus.abandoned,
              retryCount: retryCount,
              nextRetryAt: null,
              errorCode: code,
              errorMessage: message,
              updatedAt: now,
            )
          : alert.copyWith(
              status: AlertStatus.failed,
              retryCount: retryCount,
              nextRetryAt: now + _backoff.delayMsForAttempt(retryCount),
              errorCode: code,
              errorMessage: message,
              updatedAt: now,
            );
      await _box.put(id, next);
      await _refreshSummary(alert.accidentId, now);
    });
  }

  /// Cancels every still-pending alert of an accident (false alarm).
  ///
  /// Alerts that already reached the carrier are left alone; a cancellation
  /// SMS is a separate `kind = cancellation` alert created by the caller.
  Future<void> cancelPendingFor(String accidentId) {
    return _queue.run(() async {
      final now = nowMs();
      final updates = <String, EmergencyAlert>{};
      for (final alert in _alertsFor(accidentId)) {
        if (!alert.isPending) continue;
        updates[alert.id] = alert.copyWith(
          status: AlertStatus.cancelled,
          nextRetryAt: null,
          updatedAt: now,
        );
      }
      if (updates.isNotEmpty) await _box.putAll(updates);
      await _refreshSummary(accidentId, now);
    });
  }

  /// Alerts that need work now: queued alerts and failed alerts whose backoff
  /// has elapsed. This is the PendingAlertsQueue used on recovery.
  List<EmergencyAlert> due(int atMs) {
    final result = _box.values.where((alert) {
      if (alert.isDeleted) return false;
      if (alert.status == AlertStatus.queued) {
        return alert.nextRetryAt == null || alert.nextRetryAt! <= atMs;
      }
      if (alert.status == AlertStatus.failed) {
        return alert.nextRetryAt == null || alert.nextRetryAt! <= atMs;
      }
      return false;
    }).toList()
      ..sort((a, b) {
        final byCreated = a.createdAt.compareTo(b.createdAt);
        if (byCreated != 0) return byCreated;
        return a.id.compareTo(b.id);
      });
    return List<EmergencyAlert>.unmodifiable(result);
  }

  /// Every non-deleted alert of one accident, oldest first.
  List<EmergencyAlert> forAccident(String accidentId) =>
      List<EmergencyAlert>.unmodifiable(_alertsFor(accidentId));

  /// Emits the current list immediately, then after every alerts write.
  Stream<List<EmergencyAlert>> watchForAccident(String accidentId) async* {
    yield forAccident(accidentId);
    await for (final _ in _box.watch()) {
      yield forAccident(accidentId);
    }
  }

  /// Recomputes `accident.alertSummary` from the current alerts.
  Future<void> refreshAlertSummary(String accidentId) {
    return _queue.run(() => _refreshSummary(accidentId, nowMs()));
  }

  List<EmergencyAlert> _alertsFor(String accidentId) {
    final result = _box.values
        .where((a) => !a.isDeleted && a.accidentId == accidentId)
        .toList()
      ..sort((a, b) {
        final byCreated = a.createdAt.compareTo(b.createdAt);
        if (byCreated != 0) return byCreated;
        return a.id.compareTo(b.id);
      });
    return result;
  }

  /// Must be called from inside [_queue] (never through `run` again).
  Future<void> _refreshSummary(String accidentId, int now) async {
    final accident = _db.accidentsBox.get(accidentId);
    if (accident == null || accident.isDeleted) return;

    final summary = _summarize(_alertsFor(accidentId));
    if (accident.alertSummary == summary) return;

    await _db.accidentsBox.put(
      accidentId,
      accident.copyWith(alertSummary: summary, updatedAt: now),
    );
  }

  static AlertSummary _summarize(List<EmergencyAlert> alerts) {
    if (alerts.isEmpty) return AlertSummary.none;

    var sent = 0;
    var pending = 0;
    var abandoned = 0;
    for (final alert in alerts) {
      switch (alert.status) {
        case AlertStatus.delivered:
        case AlertStatus.sentToCarrier:
          sent++;
        case AlertStatus.queued:
        case AlertStatus.sending:
        case AlertStatus.failed:
          pending++;
        case AlertStatus.abandoned:
        case AlertStatus.unknown:
          abandoned++;
        case AlertStatus.cancelled:
          // A cancelled alert is neither delivered nor a delivery failure.
          break;
      }
    }

    if (pending > 0) {
      return sent > 0 ? AlertSummary.partial : AlertSummary.pending;
    }
    if (sent > 0) {
      return sent == alerts.length ? AlertSummary.sent : AlertSummary.partial;
    }
    if (abandoned > 0) return AlertSummary.failed;
    return AlertSummary.none;
  }

  int get _maxRetries {
    final settings =
        _db.settingsBox.get(SettingsKeys.singleton) ?? AppSettings();
    return settings.maxRetries < 1 ? 1 : settings.maxRetries;
  }
}
