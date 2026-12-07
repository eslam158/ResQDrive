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

/// Public alerts contract (docs/01 §9, docs/04 §1).
///
/// There is deliberately no `pendingAlertsBox`: an alert is pending when its
/// own `status` is `queued`, `sending` or `failed` (docs/01 §6).
///
/// * Alert ids are deterministic, so `createForAccident` is idempotent.
/// * `claimForSending` is a compare-and-set and has exactly one winner.
/// * Reads hide tombstones (`deletedAt != null`).
abstract interface class AlertRepository {
  factory AlertRepository(
    AppDatabase db, {
    Backoff? backoff,
    void Function()? onChanged,
  }) = HiveAlertRepository;

  /// Creates one queued SMS/initial alert per active contact using
  /// deterministic keys.
  Future<List<EmergencyAlert>> createForAccident(
    Accident accident,
    List<EmergencyContact> contacts,
    String message,
  );

  /// Creates deterministic cancellation/update follow-ups for contacts whose
  /// initial alert reached the carrier.
  Future<List<EmergencyAlert>> createFollowUp(
    Accident accident, {
    required AlertKind kind,
    required String message,
  });

  /// Atomically claims an alert for sending. Exactly one concurrent caller
  /// wins.
  Future<bool> claimForSending(String alertId);

  /// Records that the SMS composer was opened for a user-confirmed handoff.
  /// This does NOT mean the message was sent or delivered.
  Future<void> markComposerOpened(String id);

  /// Records that the phone/network reported the message as sent to carrier.
  /// Only used when the platform provides real send evidence (not composer flow).
  Future<void> markSent(String id);

  /// Records a delivery report. Only `delivered` promises actual delivery.
  Future<void> markDelivered(String id);

  /// Records a failed attempt and schedules the next retry with backoff.
  Future<void> markFailed(
    String id, {
    required String code,
    String? message,
  });

  /// Applies a failure reported by the native outbox.
  Future<void> applyNativeFailure(
    String id, {
    required String code,
    String? message,
  });

  /// Recovers alerts that were left in `sending` by a crash.
  Future<int> recoverSending();

  /// Cancels every still-pending alert of an accident (false alarm).
  Future<void> cancelPendingFor(String accidentId);

  /// Alerts that need work now: queued alerts and failed alerts whose backoff
  /// has elapsed. This is the PendingAlertsQueue used on recovery.
  List<EmergencyAlert> due(int atMs);

  /// Every non-deleted alert of one accident, oldest first.
  List<EmergencyAlert> forAccident(String accidentId);

  /// Emits the current list immediately, then after every alerts write.
  Stream<List<EmergencyAlert>> watchForAccident(String accidentId);

  /// Recomputes `accident.alertSummary` from the current alerts.
  Future<void> refreshAlertSummary(String accidentId);
}

/// Hive-backed [AlertRepository].
class HiveAlertRepository implements AlertRepository {
  HiveAlertRepository(this._db, {Backoff? backoff, void Function()? onChanged})
      : _backoff = backoff ?? Backoff.alerts,
        _queue = SerialQueue(),
        _onChanged = onChanged;

  static const AlertChannel _channel = AlertChannel.sms;
  static const AlertKind _kind = AlertKind.initial;

  final AppDatabase _db;
  final Backoff _backoff;
  final SerialQueue _queue;

  /// Called after every persisted write so the app can request a background
  /// sync. Must never throw into the write path.
  final void Function()? _onChanged;

  Box<EmergencyAlert> get _box => _db.alertsBox;

  /// Creates one queued SMS/initial alert per active contact using
  /// deterministic keys.
  ///
  /// Existing keys are skipped, so calling this twice for the same accident
  /// never duplicates an alert. Near-miss accidents never create alerts.
  @override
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
      _onChanged?.call();
      return List<EmergencyAlert>.unmodifiable(created.values);
    });
  }

  /// Creates a deterministic cancellation/update follow-up for every contact
  /// whose initial alert reached the carrier (`sentToCarrier` or `delivered`).
  ///
  /// Contacts whose initial alert never left the phone are skipped. Existing
  /// follow-up keys are skipped too, so calling this twice is idempotent.
  @override
  Future<List<EmergencyAlert>> createFollowUp(
    Accident accident, {
    required AlertKind kind,
    required String message,
  }) {
    if (kind == AlertKind.initial) {
      throw ArgumentError.value(
        kind,
        'kind',
        'Use createForAccident for initial alerts',
      );
    }

    return _queue.run(() async {
      if (accident.isDeleted || !accident.isCrashLike) {
        return const <EmergencyAlert>[];
      }

      final now = nowMs();
      final seenContacts = <String>{};
      final created = <String, EmergencyAlert>{};
      for (final initial in _alertsFor(accident.id)) {
        if (initial.kind != AlertKind.initial) continue;
        if (initial.status != AlertStatus.sentToCarrier &&
            initial.status != AlertStatus.delivered) {
          continue;
        }
        if (!seenContacts.add(initial.contactId)) continue;

        final id = EmergencyAlert.buildId(
          accidentId: accident.id,
          contactId: initial.contactId,
          channel: _channel,
          kind: kind,
        );
        if (_box.containsKey(id)) continue;

        created[id] = EmergencyAlert(
          id: id,
          accidentId: accident.id,
          contactId: initial.contactId,
          contactNameSnapshot: initial.contactNameSnapshot,
          phoneSnapshot: initial.phoneSnapshot,
          channel: _channel,
          kind: kind,
          message: message,
          status: AlertStatus.queued,
          createdAt: now,
          updatedAt: now,
        );
      }

      if (created.isNotEmpty) await _box.putAll(created);
      if (created.isNotEmpty) _onChanged?.call();
      return List<EmergencyAlert>.unmodifiable(created.values);
    });
  }

  /// Atomically moves a `queued` alert, or a `failed` alert whose backoff has
  /// elapsed, to `sending`. Exactly one concurrent caller wins.
  ///
  /// Alerts older than 60 minutes or with no attempts left are abandoned
  /// instead, so a stale alert is never sent from a phone that was off.
  @override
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
        _onChanged?.call();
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
      _onChanged?.call();
      return true;
    });
  }

  /// Records that the SMS composer was opened for a user-confirmed handoff.
  @override
  Future<void> markComposerOpened(String id) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status == AlertStatus.cancelled ||
          alert.status == AlertStatus.abandoned) {
        return;
      }
      if (alert.status == AlertStatus.delivered ||
          alert.status == AlertStatus.sentToCarrier ||
          alert.status == AlertStatus.composerOpened) {
        return;
      }
      final now = nowMs();
      await _box.put(
        id,
        alert.copyWith(
          status: AlertStatus.composerOpened,
          sentAt: null,
          lastAttemptAt: alert.lastAttemptAt ?? now,
          nextRetryAt: null,
          errorCode: null,
          errorMessage: null,
          updatedAt: now,
        ),
      );
      await _refreshSummary(alert.accidentId, now);
      _onChanged?.call();
    });
  }

  /// Records that the phone/network reported the message as sent to carrier.
  @override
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
      _onChanged?.call();
    });
  }

  /// Records a delivery report. Only `delivered` promises actual delivery.
  @override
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
      _onChanged?.call();
    });
  }

  /// Records a failed attempt and schedules the next retry with backoff.
  ///
  /// Only an alert currently in `sending` is accepted, so a duplicated failure
  /// callback cannot inflate `retryCount`. When retries are exhausted (max
  /// attempts or 60 minutes after creation) the alert becomes `abandoned`.
  @override
  Future<void> markFailed(
    String id, {
    required String code,
    String? message,
  }) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status != AlertStatus.sending) return;
      await _fail(alert, code: code, message: message);
    });
  }

  /// Applies a failure reported by the native outbox.
  ///
  /// Native sending may not have called [claimForSending] first, so a queued
  /// alert is accepted as well. Duplicate outbox lines are ignored once the
  /// alert is already failed/abandoned.
  @override
  Future<void> applyNativeFailure(
    String id, {
    required String code,
    String? message,
  }) {
    return _queue.run(() async {
      final alert = _box.get(id);
      if (alert == null || alert.isDeleted) return;
      if (alert.status != AlertStatus.queued &&
          alert.status != AlertStatus.sending) {
        return;
      }
      await _fail(alert, code: code, message: message);
    });
  }

  /// Recovers alerts that were left in `sending` by a crash.
  ///
  /// At-least-once: the first recovery puts the alert back in the queue with
  /// `RESENT_AFTER_CRASH`; if it crashes again while sending, the alert is
  /// abandoned instead of being resent forever (docs/01 §9).
  @override
  Future<int> recoverSending() {
    return _queue.run(() async {
      final now = nowMs();
      final updates = <String, EmergencyAlert>{};
      final accidentIds = <String>{};
      for (final alert in _box.values) {
        if (alert.isDeleted || alert.status != AlertStatus.sending) continue;

        accidentIds.add(alert.accidentId);
        final exhausted = _backoff.isExhausted(
          alert.retryCount,
          createdAtMs: alert.createdAt,
          nowMs: now,
          maxAttempts: _maxRetries,
        );
        if (alert.errorCode == 'RESENT_AFTER_CRASH' || exhausted) {
          updates[alert.id] = alert.copyWith(
            status: AlertStatus.abandoned,
            nextRetryAt: null,
            updatedAt: now,
          );
        } else {
          updates[alert.id] = alert.copyWith(
            status: AlertStatus.queued,
            nextRetryAt: null,
            errorCode: 'RESENT_AFTER_CRASH',
            updatedAt: now,
          );
        }
      }

      if (updates.isNotEmpty) await _box.putAll(updates);
      for (final accidentId in accidentIds) {
        await _refreshSummary(accidentId, now);
      }
      if (updates.isNotEmpty) _onChanged?.call();
      return updates.length;
    });
  }

  /// Must be called from inside [_queue].
  Future<void> _fail(
    EmergencyAlert alert, {
    required String code,
    String? message,
  }) async {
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
    await _box.put(alert.id, next);
    await _refreshSummary(alert.accidentId, now);
    _onChanged?.call();
  }

  /// Cancels every still-pending alert of an accident (false alarm).
  ///
  /// Alerts that already reached the carrier are left alone; a cancellation
  /// SMS is a separate `kind = cancellation` alert created by the caller.
  @override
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
      if (updates.isNotEmpty) _onChanged?.call();
    });
  }

  /// Alerts that need work now: queued alerts and failed alerts whose backoff
  /// has elapsed. This is the PendingAlertsQueue used on recovery.
  @override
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
  @override
  List<EmergencyAlert> forAccident(String accidentId) =>
      List<EmergencyAlert>.unmodifiable(_alertsFor(accidentId));

  /// Emits the current list immediately, then after every alerts write.
  @override
  Stream<List<EmergencyAlert>> watchForAccident(String accidentId) async* {
    yield forAccident(accidentId);
    await for (final _ in _box.watch()) {
      yield forAccident(accidentId);
    }
  }

  /// Recomputes `accident.alertSummary` from the current alerts.
  @override
  Future<void> refreshAlertSummary(String accidentId) {
    return _queue.run(() async {
      await _refreshSummary(accidentId, nowMs());
      _onChanged?.call();
    });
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
    // The accident summary describes the initial emergency alert only.
    // Cancellation/update follow-ups are tracked on their own records and must
    // not turn a fully delivered accident back into "partial".
    final initial = alerts
        .where((alert) => alert.kind == AlertKind.initial)
        .toList(growable: false);
    if (initial.isEmpty) return AlertSummary.none;

    var sent = 0;
    var pending = 0;
    var handedOff = 0;
    var abandoned = 0;
    for (final alert in initial) {
      switch (alert.status) {
        case AlertStatus.delivered:
        case AlertStatus.sentToCarrier:
          sent++;
        case AlertStatus.queued:
        case AlertStatus.sending:
        case AlertStatus.failed:
          pending++;
        case AlertStatus.composerOpened:
          // User-confirmed handoff only; delivery is unverified.
          handedOff++;
        case AlertStatus.abandoned:
        case AlertStatus.unknown:
          abandoned++;
        case AlertStatus.cancelled:
          // A cancelled alert is neither delivered nor a delivery failure.
          break;
      }
    }

    if (pending > 0) {
      return (sent > 0 || handedOff > 0)
          ? AlertSummary.partial
          : AlertSummary.pending;
    }
    if (handedOff > 0) {
      // Composer was opened but send/delivery was not verified.
      return AlertSummary.partial;
    }
    if (sent > 0) {
      return sent == initial.length ? AlertSummary.sent : AlertSummary.partial;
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
