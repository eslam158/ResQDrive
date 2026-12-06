import 'dart:async';
import 'dart:math' as math;

import '../../data/data.dart';
import '../../data/util/time.dart';
import 'sync_mapper.dart';
import 'sync_remote.dart';
import 'sync_status.dart';

/// Offline-first cloud sync engine (docs/06 §5–§7).
///
/// The emergency path never calls this class. It only reads/writes Hive
/// through [LocalData] and talks to the cloud through [SyncRemote].
class SyncService {
  SyncService({
    required LocalData localData,
    required SyncRemote? remote,
    required bool Function() isSignedIn,
    String? Function()? currentUserId,
    Stream<bool>? connectivity,
    int Function()? clock,
    Duration debounce = const Duration(seconds: 8),
    Duration retryBase = const Duration(seconds: 30),
    Duration retryCap = const Duration(minutes: 15),
    int batchSize = 100,
    int pullLimit = 500,
    bool autoRetry = true,
    int tripRetentionDays = 180,
    int nearMissRetentionDays = 90,
  })  : _local = localData,
        _remote = remote,
        _isSignedIn = isSignedIn,
        _currentUserId = currentUserId,
        _clock = clock ?? nowMs,
        _debounce = debounce,
        _retryBase = retryBase,
        _retryCap = retryCap,
        _batchSize = batchSize,
        _pullLimit = pullLimit,
        _autoRetry = autoRetry,
        _tripRetentionMs = Duration(days: tripRetentionDays).inMilliseconds,
        _nearMissRetentionMs =
            Duration(days: nearMissRetentionDays).inMilliseconds {
    _backoff = _retryBase;
    _status = SyncStatus(
      lastSyncedAt: _local.lastSyncOkAt,
      pendingCount: _local.syncStore.dirtyCount(),
    );

    if (connectivity != null) {
      _connectivitySub = connectivity.listen(
        _onConnectivity,
        onError: (Object _) {},
      );
    }
  }

  static const String restoredNotSent = 'RESTORED_NOT_SENT';

  final LocalData _local;
  final SyncRemote? _remote;
  final bool Function() _isSignedIn;
  final String? Function()? _currentUserId;
  final int Function() _clock;
  final Duration _debounce;
  final Duration _retryBase;
  final Duration _retryCap;
  final int _batchSize;
  final int _pullLimit;
  final bool _autoRetry;
  final int _tripRetentionMs;
  final int _nearMissRetentionMs;

  final StreamController<SyncStatus> _statusController =
      StreamController<SyncStatus>.broadcast();
  final StreamController<RestoreProgress> _restoreController =
      StreamController<RestoreProgress>.broadcast();

  late SyncStatus _status;
  late Duration _backoff;

  StreamSubscription<bool>? _connectivitySub;
  Timer? _debounceTimer;
  Timer? _retryTimer;

  Future<void>? _running;
  bool _rerun = false;
  bool _restoring = false;
  bool _online = true;
  bool _disposed = false;

  /// Rows that did not sync because the emergency was active. They are picked
  /// up by the next trigger after the accident settles.
  bool _deferred = false;

  SyncStatus get status => _status;

  /// Emits the current state immediately, then every change.
  Stream<SyncStatus> watchStatus() async* {
    yield _status;
    yield* _statusController.stream;
  }

  /// Progress of the last/current [restoreFromCloud] call.
  Stream<RestoreProgress> watchRestoreProgress() => _restoreController.stream;

  /// Called after repositories persist a write. Debounced by default so a
  /// burst of edits becomes one sync.
  void requestSync({bool debounce = true}) {
    if (_disposed || _restoring) return;
    if (!_signedIn()) {
      _emit(state: SyncState.offline);
      return;
    }

    if (!debounce) {
      unawaited(syncNow());
      return;
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, () {
      if (!_disposed) unawaited(syncNow());
    });
  }

  /// Push dirty rows, then pull incrementally. Safe to call anytime.
  Future<void> syncNow() {
    if (_disposed || _restoring) return Future<void>.value();

    final running = _running;
    if (running != null) {
      _rerun = true;
      return running;
    }

    final future = _run();
    _running = future;
    return future.whenComplete(() {
      if (identical(_running, future)) _running = null;
      if (_rerun && !_disposed && !_restoring) {
        _rerun = false;
        unawaited(syncNow());
      }
    });
  }

  /// Full pull for a new phone (docs/06 §6).
  ///
  /// Settings and contacts are applied first and `emergency_snapshot.json` is
  /// rewritten before history is pulled. Callers normally launch this without
  /// awaiting it and follow [watchRestoreProgress]; the app is already
  /// protective once the future reaches the snapshot step.
  Future<RestoreResult> restoreFromCloud() async {
    if (_disposed) return const RestoreResult(deferred: true);

    final remote = _remote;
    if (!_signedIn() || remote == null || !_online) {
      _emit(state: SyncState.offline);
      return const RestoreResult(unavailable: true);
    }

    if (_restoring) return const RestoreResult(deferred: true);

    // Never race a normal push/pull: let it finish first.
    final running = _running;
    if (running != null) await running;

    if (!_local.historyReady || _local.syncStore.emergencyBusy) {
      _deferred = true;
      _emit(state: SyncState.idle);
      return const RestoreResult(deferred: true);
    }

    _restoring = true;
    _deferred = false;
    _emit(state: SyncState.syncing);
    try {
      await _local.syncStore.clearPullCursors();

      final settings = await _pullTable(
        remote,
        SyncTables.settings,
        full: true,
        onProgress: _progress,
      );
      final contacts = await _pullTable(
        remote,
        SyncTables.contacts,
        full: true,
        onProgress: _progress,
      );

      _progress(RestoreProgress(
        phase: 'snapshot',
        restored: settings + contacts,
      ));
      await _local.rewriteSnapshot();

      final accidents = await _pullTable(
        remote,
        SyncTables.accidents,
        full: true,
        onProgress: _progress,
      );
      final alerts = await _pullTable(
        remote,
        SyncTables.alerts,
        full: true,
        onProgress: _progress,
      );
      final trips = await _pullTable(
        remote,
        SyncTables.trips,
        full: true,
        onProgress: _progress,
      );

      final now = _clock();
      await _local.syncStore.setLastFullRestoreAt(now);
      await _local.syncStore.setLastSyncOkAt(now);

      final userId = _currentUserId?.call();
      if (userId != null) await _local.setOwnerUserId(userId);

      _progress(const RestoreProgress(phase: 'done', done: true));
      _emit(
        state: SyncState.idle,
        lastSyncedAt: now,
      );

      return RestoreResult(
        settings: settings,
        contacts: contacts,
        accidents: accidents,
        alerts: alerts,
        trips: trips,
      );
    } catch (error) {
      _emit(state: SyncState.error);
      return RestoreResult(error: error);
    } finally {
      _restoring = false;
    }
  }

  Future<void> _run() async {
    final remote = _remote;
    if (!_signedIn() || remote == null || !_online) {
      _emit(state: SyncState.offline);
      return;
    }

    if (!_local.historyReady || _local.syncStore.emergencyBusy) {
      // History boxes open after the first frame; syncing earlier would pull
      // trips into a closed box and still advance the cursor (data loss).
      // Never sync during countdown / pending alerts either (docs/06 §5).
      _deferred = true;
      _emit(state: SyncState.idle);
      return;
    }
    _deferred = false;

    _retryTimer?.cancel();
    _emit(state: SyncState.syncing);

    try {
      await _pushAll(remote);
      await _pullAll(remote);

      // A pull can re-materialize a tombstone that this phone just pushed
      // (its cursor may not have reached that row yet). It is already in the
      // cloud, so it is safe to hard-delete it again locally.
      for (final table in SyncTables.pushOrder) {
        await _local.syncStore.hardDeletePushedTombstones(table);
      }

      final now = _clock();
      await _local.syncStore.setLastSyncOkAt(now);
      _backoff = _retryBase;
      _emit(state: SyncState.idle, lastSyncedAt: now);
    } catch (_) {
      _emit(state: SyncState.error);
      _scheduleRetry();
    }
  }

  // ---------------------------------------------------------------------------
  // Push
  // ---------------------------------------------------------------------------

  Future<void> _pushAll(SyncRemote remote) async {
    for (final table in SyncTables.pushOrder) {
      await _pushTable(remote, table);
      // Tombstones are safe to hard-delete only once the watermark covers
      // them, i.e. after a successful push (docs/06 §4).
      await _local.syncStore.hardDeletePushedTombstones(table);
    }
  }

  Future<void> _pushTable(SyncRemote remote, String table) async {
    final store = _local.syncStore;
    final watermark = store.watermarkFor(table);
    final dirty = store.rawRows(table).where((row) {
      return SyncStore.rowUpdatedAt(row) > watermark;
    }).toList()
      ..sort((a, b) =>
          SyncStore.rowUpdatedAt(a).compareTo(SyncStore.rowUpdatedAt(b)));

    for (var start = 0; start < dirty.length; start += _batchSize) {
      final end = math.min(start + _batchSize, dirty.length);
      final batch = dirty.sublist(start, end);
      final payload = batch
          .map((row) => SyncMapper.toRow(table, row))
          .toList(growable: false);

      // Idempotent: ids are client-generated, so a retried batch cannot
      // create duplicates. The watermark advances only after this succeeds.
      await remote.upsert(table, payload);

      var maxUpdatedAt = watermark;
      for (final row in batch) {
        maxUpdatedAt = math.max(maxUpdatedAt, SyncStore.rowUpdatedAt(row));
      }
      await store.setWatermark(table, maxUpdatedAt);
      _emit(state: SyncState.syncing);
    }
  }

  // ---------------------------------------------------------------------------
  // Pull
  // ---------------------------------------------------------------------------

  Future<void> _pullAll(SyncRemote remote) async {
    for (final table in SyncTables.pushOrder) {
      await _pullTable(remote, table, full: false);
    }
  }

  /// Pulls one table until the server has no more rows.
  ///
  /// [full] ignores the stored cursor (restore). Returns how many rows were
  /// applied locally.
  Future<int> _pullTable(
    SyncRemote remote,
    String table, {
    required bool full,
    void Function(RestoreProgress progress)? onProgress,
  }) async {
    final store = _local.syncStore;
    var cursor = full ? null : store.pullCursorFor(table);
    var applied = 0;

    while (true) {
      final rows = await remote.pullSince(
        table,
        cursor,
        limit: _pullLimit,
      );
      if (rows.isEmpty) break;

      final models = <Object>[];
      for (final row in rows) {
        final id = SyncMapper.rowId(table, row);
        final remoteUpdatedAt = SyncMapper.remoteUpdatedAt(row);
        final localUpdatedAt = store.localUpdatedAt(table, id);

        // Last-write-wins. Equal versions are already in sync. A full restore
        // always replaces settings, because a fresh install just wrote
        // defaults with "now" as their updatedAt.
        final force = full && table == SyncTables.settings;
        if (!force &&
            localUpdatedAt != null &&
            remoteUpdatedAt <= localUpdatedAt) {
          continue;
        }
        if (_skipForRetention(table, row)) continue;

        models.add(_preserveDeviceFields(
          table,
          _normalize(table, SyncMapper.fromRow(table, row)),
        ));
      }

      if (models.isNotEmpty) {
        await store.putModels(table, models);
        applied += models.length;
      }

      final lastCursor = SyncMapper.serverUpdatedAt(rows.last);
      if (lastCursor != null) {
        // Persist only after the batch was applied, so a crash re-pulls it.
        await store.setPullCursor(table, lastCursor);
        cursor = lastCursor;
      }

      onProgress?.call(RestoreProgress(phase: table, restored: applied));
      if (rows.length < _pullLimit) break;
    }

    return applied;
  }

  /// History older than the retention windows is not restored (docs/06 §5).
  bool _skipForRetention(String table, Map<String, dynamic> row) {
    if (SyncMapper.isTombstone(row)) return false;
    final now = _clock();

    if (table == SyncTables.trips) {
      final startedAt = _int(row['started_at_ms']);
      if (startedAt != null && startedAt < now - _tripRetentionMs) return true;
    }

    if (table == SyncTables.accidents) {
      final eventClass = _int(row['event_class']);
      final detectedAt = _int(row['detected_at_ms']);
      if (eventClass == EventClass.nearMiss.code &&
          detectedAt != null &&
          detectedAt < now - _nearMissRetentionMs) {
        return true;
      }
    }

    return false;
  }

  /// Keeps device-local fields out of the cloud round-trip.
  Object _preserveDeviceFields(String table, Object model) {
    if (table == SyncTables.settings && model is AppSettings) {
      final localDebug = _local.settings.current.debugLogging;
      if (model.debugLogging != localDebug) {
        return model.copyWith(debugLogging: localDebug);
      }
    }
    return model;
  }

  /// Safety normalization from docs/06 §6: restored history is never resumed.
  Object _normalize(String table, Object model) {
    if (table == SyncTables.alerts && model is EmergencyAlert) {
      if (model.status == AlertStatus.queued ||
          model.status == AlertStatus.sending ||
          model.status == AlertStatus.failed) {
        return model.copyWith(
          status: AlertStatus.abandoned,
          errorCode: restoredNotSent,
          nextRetryAt: null,
        );
      }
    }

    if (table == SyncTables.accidents && model is Accident) {
      if (model.isCountdownActive) {
        return model.copyWith(status: AccidentStatus.expired);
      }
    }

    if (table == SyncTables.trips &&
        model is Trip &&
        model.status == TripStatus.active) {
      return model.copyWith(status: TripStatus.interrupted);
    }

    return model;
  }

  // ---------------------------------------------------------------------------
  // Status / triggers
  // ---------------------------------------------------------------------------

  void _onConnectivity(bool online) {
    final regained = online && !_online;
    _online = online;

    if (!online) {
      _emit(state: SyncState.offline);
      return;
    }
    if (regained && _signedIn() && !_restoring) {
      // A restore interrupted by the network must finish before normal
      // incremental sync can be trusted on this phone.
      if (_local.lastFullRestoreAt == null) {
        unawaited(restoreFromCloud());
      } else {
        requestSync(debounce: false);
      }
    }
  }

  void _scheduleRetry() {
    if (!_autoRetry || _disposed) return;
    _retryTimer?.cancel();

    final delay = _backoff;
    _retryTimer = Timer(delay, () {
      if (!_disposed && _signedIn()) unawaited(syncNow());
    });

    final doubled = _backoff * 2;
    _backoff = doubled > _retryCap ? _retryCap : doubled;
  }

  bool get isDeferred => _deferred;

  void _progress(RestoreProgress progress) {
    if (!_restoreController.isClosed) _restoreController.add(progress);
  }

  void _emit({
    SyncState? state,
    int? lastSyncedAt,
    int? pendingCount,
  }) {
    if (_disposed) return;
    _status = SyncStatus(
      state: state ?? _status.state,
      lastSyncedAt: lastSyncedAt ?? _status.lastSyncedAt,
      pendingCount: pendingCount ?? _local.syncStore.dirtyCount(),
      message: _status.message,
    );
    if (!_statusController.isClosed) _statusController.add(_status);
  }

  bool _signedIn() {
    try {
      return _isSignedIn();
    } catch (_) {
      return false;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    await _connectivitySub?.cancel();
    await _statusController.close();
    await _restoreController.close();
  }

  static int? _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
