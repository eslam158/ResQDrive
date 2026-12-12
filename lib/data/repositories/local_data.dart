import 'dart:async';

import '../db/app_database.dart';
import '../enums/enums.dart';
import '../services/cleanup_service.dart';
import '../services/log_repository.dart';
import '../services/migration_runner.dart';
import '../services/native_outbox_ingestor.dart';
import '../services/native_snapshot_writer.dart';
import '../services/recovery_service.dart';
import 'accident_repository.dart';
import 'alert_repository.dart';
import 'contacts_repository.dart';
import 'settings_repository.dart';
import 'sync_store.dart';
import 'trip_repository.dart';

/// The only public entry point to local data (docs/04 §1).
///
/// It owns the Hive bootstrap and exposes repositories/services — never a
/// `Box` and never [AppDatabase]. UI, emergency, sync and native-ingest code
/// must go through this object.
///
/// ```dart
/// final local = await LocalData.open();
/// final contacts = local.contacts.activeOrdered(); // synchronous
/// final settings = local.settings.current;         // synchronous
/// ```
class LocalData {
  LocalData._(
    this._db, {
    required this.settings,
    required this.contacts,
    required this.trips,
    required this.accidents,
    required this.alerts,
    required this.logs,
    required this.snapshotWriter,
    required this.outbox,
    required this.recovery,
    required this.cleanup,
    required this.migrations,
    required this.syncStore,
  });

  final AppDatabase _db;

  final SettingsRepository settings;
  final ContactsRepository contacts;
  final TripRepository trips;
  final AccidentRepository accidents;
  final AlertRepository alerts;

  final LogRepository logs;
  final NativeSnapshotWriter snapshotWriter;
  final NativeOutboxIngestor outbox;
  final RecoveryService recovery;
  final CleanupService cleanup;
  final MigrationRunner migrations;

  /// Narrow sync-engine view over Hive. It is part of the data layer so
  /// `lib/data` never has to import the sync feature or Supabase.
  final SyncStore syncStore;

  /// Called after every persisted user-data write (settings, contacts,
  /// accidents, alerts, trips). The app uses it to request a debounced sync;
  /// it must never block or throw into the write path.
  void Function()? onLocalWrite;

  bool _startupTasksRun = false;

  /// Last scheduled fire-and-forget snapshot write. [close] awaits it so Hive
  /// is not shut down while a snapshot file is still being written.
  Future<void>? _pendingSnapshotWrite;

  /// Opens the critical boxes (and, by default, trips) and makes sure the
  /// singleton settings record exists.
  ///
  /// Pass `openDeferred: false` when the app wants to reach the first frame
  /// first; then call [openDeferredBoxes] before using [trips]. Trips and the
  /// log box are optional for starting (docs/01 §13). Outbox ingestion and
  /// crash recovery run automatically only after the deferred boxes are open.
  static Future<LocalData> open({
    String? directory,
    bool openDeferred = true,
  }) async {
    final db = await AppDatabase.init(
      directory: directory,
      openDeferred: openDeferred,
    );
    final snapshotWriter = NativeSnapshotWriter(db.directory);

    // The snapshot writer must run after every contacts/settings write
    // (docs/04 §6). The callback is synchronous and only schedules the write,
    // so the repository write path never waits for the file.
    late final LocalData local;
    final settings = SettingsRepository(
      db,
      onChanged: () => local._afterSettingsOrContactsWrite(),
    );
    final contacts = ContactsRepository(
      db,
      onChanged: () => local._afterSettingsOrContactsWrite(),
    );
    final trips = TripRepository(
      db,
      onChanged: () => local._notifyLocalWrite(),
    );
    final accidents = AccidentRepository(
      db,
      onChanged: () => local._notifyLocalWrite(),
    );
    final alerts = AlertRepository(
      db,
      onChanged: () => local._notifyLocalWrite(),
    );
    final logs = LogRepository(db);

    local = LocalData._(
      db,
      settings: settings,
      contacts: contacts,
      trips: trips,
      accidents: accidents,
      alerts: alerts,
      logs: logs,
      snapshotWriter: snapshotWriter,
      outbox: NativeOutboxIngestor(
        db,
        accidents: accidents,
        alerts: alerts,
        contacts: contacts,
        logs: logs,
      ),
      recovery: RecoveryService(
        db,
        trips: trips,
        accidents: accidents,
        alerts: alerts,
        logs: logs,
      ),
      cleanup: CleanupService(db, logs: logs),
      migrations: MigrationRunner(db),
      syncStore: SyncStore(db),
    );
    await local.settings.ensureDefaults();
    if (openDeferred) await local.runStartupTasks();
    return local;
  }

  /// Opens the trips and lazy-log boxes after the first frame.
  Future<void> openDeferredBoxes() async {
    await _db.openDeferredBoxes();
    await runStartupTasks();
  }

  /// Ingests the native outbox again while the app is already running.
  ///
  /// [runStartupTasks] only runs once per process, but the native service can write a new
  /// accident (crash with the app closed -> SMS sent natively) while the process stays alive and
  /// the user later brings the app back to the foreground. Safe to call any time: it does nothing
  /// until the deferred boxes are open, and replays are idempotent.
  Future<void> ingestNativeOutbox() async {
    if (!_db.deferredBoxesOpen) return;
    try {
      await outbox.ingest();
    } catch (e) {
      await logs.add('recovery', 'Outbox ingest failed on resume: $e',
          level: LogLevel.error);
    }
  }

  /// Ingests the native outbox and recovers interrupted work.
  ///
  /// Idempotent and safe to call twice. It does nothing until the deferred
  /// boxes (history) are open, matching the startup sequence in docs/01 §14.
  Future<void> runStartupTasks() async {
    if (_startupTasksRun || !_db.deferredBoxesOpen) return;
    _startupTasksRun = true;
    try {
      await outbox.ingest();
    } catch (e) {
      await logs.add('recovery', 'Outbox ingest failed during startup: $e',
          level: LogLevel.error);
    }
    try {
      await recovery.run();
    } catch (e) {
      await logs.add('recovery', 'Recovery run failed during startup: $e',
          level: LogLevel.error);
    }

    // Corruption/quarantine reports are collected before the lazy log box can
    // be opened, so write them here once logging is available.
    for (final report in _db.recoveredBoxes) {
      try {
        await logs.add(
          'recovery',
          report.toString(),
          level: LogLevel.error,
        );
      } catch (_) {}
    }
    if (_db.snapshotReconcile.changed) {
      try {
        await logs.add(
          'recovery',
          'Snapshot reconcile restored settings/contacts: '
              '${_db.snapshotReconcile}',
          level: LogLevel.warning,
        );
      } catch (_) {}
    }

    try {
      await logs.trim();
    } catch (_) {}
  }

  /// Called after settings/contacts writes: refresh the native snapshot and
  /// ask the app for a (debounced) sync.
  void _afterSettingsOrContactsWrite() {
    _scheduleSnapshotWrite();
    _notifyLocalWrite();
  }

  /// Fire-and-forget notification for the sync layer. Errors from listeners
  /// never reach the repository write path.
  void _notifyLocalWrite() {
    final callback = onLocalWrite;
    if (callback == null) return;
    try {
      callback();
    } catch (_) {
      // Sync scheduling is best effort.
    }
  }

  /// Rewrites `emergency_snapshot.json` and waits for the file to be written.
  ///
  /// Restore calls this right after settings + contacts have been applied, so
  /// the native emergency path is protective before history is restored.
  Future<void> rewriteSnapshot() async {
    final write = _writeSnapshot();
    _pendingSnapshotWrite = write;
    await write;
  }

  /// Schedules an immediate native snapshot rewrite (debounce 0).
  ///
  /// Called after every contacts/settings write. It is fire-and-forget so the
  /// emergency path never waits for the snapshot file; failures are logged.
  void _scheduleSnapshotWrite() {
    // `NativeSnapshotWriter` serializes internally, so awaiting only the most
    // recently scheduled write is enough to drain every earlier one.
    _pendingSnapshotWrite = _writeSnapshot();
    unawaited(_pendingSnapshotWrite);
  }

  Future<void> _writeSnapshot() async {
    try {
      await snapshotWriter.write(
        settings: settings.current,
        contacts: contacts.all(),
      );
    } catch (error) {
      try {
        await logs.add(
          'snapshot',
          'Failed to write emergency snapshot: $error',
          level: LogLevel.error,
        );
      } catch (_) {
        // Logging must never break the write path.
      }
    }
  }

  /// Flushes every open box to disk.
  Future<void> flush() async {
    await _drainSnapshotWrites();
    await _db.flush();
  }

  /// Marks a clean shutdown and closes every box. Safe to call twice.
  Future<void> close({bool clean = true}) async {
    await _drainSnapshotWrites();
    await _db.close(clean: clean);
  }

  Future<void> _drainSnapshotWrites() async {
    final pending = _pendingSnapshotWrite;
    if (pending == null) return;
    try {
      await pending;
    } catch (_) {
      // Snapshot failures are already logged by [_writeSnapshot].
    }
  }

  /// Clears all local user data (sign-out / account switch).
  Future<void> clearAllData() => _db.clearAllData();

  /// The account that owns the local Hive data, if any (docs/03 Meta).
  String? get ownerUserId => _db.meta.ownerUserId;

  /// Records the signed-in account. Called only after a successful login.
  Future<void> setOwnerUserId(String? userId) =>
      _db.meta.setOwnerUserId(userId);

  /// Last successful sync time (epoch ms), or `null` if never synced.
  int? get lastSyncOkAt => _db.meta.lastSyncOkAt;

  /// When the last full cloud restore completed, or `null`.
  int? get lastFullRestoreAt => _db.meta.lastFullRestoreAt;

  /// True once the deferred history boxes (trips/logs) are open.
  ///
  /// Sync must wait for this: pulling trips into a closed box would advance the
  /// pull cursor without applying the rows.
  bool get historyReady => _db.deferredBoxesOpen;

  /// Removes only the cloud bookkeeping keys (used by account switch).
  Future<void> clearSyncState() => _db.meta.clearSyncState();

  /// True when a synced table has rows newer than its push watermark.
  ///
  /// Used by the sign-out warning. With no sync service yet every user row is
  /// treated as unsynced, which is the safe answer.
  bool get hasUnsyncedLocalData => _db.hasUnsyncedLocalData;

  /// Wipes Hive, the native emergency snapshot and all sync bookkeeping.
  ///
  /// Order matters: drain scheduled snapshot writes and delete the file before
  /// clearing Hive, so the startup reconciler cannot restore the old account's
  /// contacts from a stale snapshot on the next launch.
  Future<void> wipeUserData() async {
    await _drainSnapshotWrites();
    await snapshotWriter.delete();
    await _db.clearAllData();
  }

  /// Boxes that had to be quarantined/rebuilt during this start. Names only,
  /// so no Hive type leaks into the UI layer.
  List<String> get recoveredBoxNames =>
      List<String>.unmodifiable(_db.recoveredBoxes.map((r) => r.boxName));

  bool get hadRecovery => _db.recoveredBoxes.isNotEmpty;

  /// True when the startup snapshot reconciliation restored anything.
  bool get restoredFromSnapshot => _db.snapshotReconcile.changed;
}
