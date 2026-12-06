import 'dart:io';
import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../enums/enums.dart';
import '../models/models.dart';
import '../services/migration_runner.dart';
import '../util/ids.dart';
import 'box_names.dart';
import 'corruption.dart';
import 'meta_store.dart';
import 'snapshot_reconciler.dart';
import 'storage_keys.dart';

/// Compacts a box once more than ~20 deleted entries have accumulated
/// (docs/01 §13). `deletedEntries` is the number of deleted frames.
bool _compactWhenDeleted(int entries, int deletedEntries) =>
    deletedEntries > 20;

/// Owns Hive: initialization, adapter registration, corruption recovery and
/// typed box access for repositories.
///
/// Boxes are never exposed outside `lib/data/`. Repositories in
/// `lib/data/repositories/` receive this object and use the box accessors;
/// the public barrel (Phase 9) will not export them.
class AppDatabase {
  AppDatabase._({
    required this.directory,
    required Box<AppSettings> settingsBox,
    required Box<EmergencyContact> contactsBox,
    required Box<Accident> accidentsBox,
    required Box<EmergencyAlert> alertsBox,
    required Box<dynamic> metaBox,
    required this.ids,
    required this.recoveredBoxes,
  })  : _settingsBox = settingsBox,
        _contactsBox = contactsBox,
        _accidentsBox = accidentsBox,
        _alertsBox = alertsBox,
        _metaBox = metaBox,
        meta = MetaStore(metaBox);

  /// The current local schema version. Increment when a migration is added.
  static const int currentSchemaVersion = 1;

  final String directory;
  final IdGenerator ids;
  final MetaStore meta;

  /// Every box that had to be recreated during this start, for the log/UI.
  final List<CorruptionReport> recoveredBoxes;

  /// What the startup snapshot reconciliation changed (Phase 3 safety net).
  SnapshotReconcileResult snapshotReconcile = const SnapshotReconcileResult();

  /// The result of the schema migration run performed during [init].
  MigrationResult? migrationResult;

  final Box<AppSettings> _settingsBox;
  final Box<EmergencyContact> _contactsBox;
  final Box<Accident> _accidentsBox;
  final Box<EmergencyAlert> _alertsBox;
  final Box<dynamic> _metaBox;

  Box<Trip>? _tripsBox;
  LazyBox<LogEntry>? _logBox;
  LazyBox<DebugWindow>? _debugWindowsBox;

  bool _closed = false;

  /// Internal to `lib/data/`; never exported by the public barrel.
  Box<AppSettings> get settingsBox => _settingsBox;

  Box<EmergencyContact> get contactsBox => _contactsBox;

  Box<Accident> get accidentsBox => _accidentsBox;

  Box<EmergencyAlert> get alertsBox => _alertsBox;

  Box<dynamic> get metaBox => _metaBox;

  Box<Trip> get tripsBox {
    final box = _tripsBox;
    if (box == null) {
      throw StateError('tripsBox is not open yet; call openDeferredBoxes()');
    }
    return box;
  }

  /// Null until [openDeferredBoxes] succeeds; recovery/cleanup use this so they
  /// can run without crashing when history is unavailable.
  Box<Trip>? get tripsBoxOrNull => _tripsBox;

  /// True once the deferred (history/log) boxes are open.
  bool get deferredBoxesOpen => _tripsBox != null;

  LazyBox<LogEntry>? get logBox => _logBox;

  LazyBox<DebugWindow>? get debugWindowsBox => _debugWindowsBox;

  bool get isClosed => _closed;

  /// Opens the critical boxes in parallel before `runApp` (docs/01 §13).
  ///
  /// [directory] is optional and only used by tests; production uses
  /// `getApplicationSupportDirectory()`, which maps to Android `filesDir` —
  /// the location the native side reads `emergency_snapshot.json` from
  /// (docs/04 §6). If a box file is corrupt it is renamed to
  /// `*.corrupt-<timestamp>`, an empty box is opened, and settings/contacts are
  /// rebuilt from `emergency_snapshot.json` when present. The app still starts.
  static Future<AppDatabase> init({
    String? directory,
    bool openDeferred = false,
    void Function(CorruptionReport report)? onCorruption,
  }) async {
    final dir = directory ?? (await getApplicationSupportDirectory()).path;
    // `hive_ce_flutter`'s initFlutter() is not used: version 2.6.0 builds a
    // native zlib code asset on Windows, which needs MSVC. `Hive.init` is the
    // same initialisation minus the optional Flutter Color/TimeOfDay adapters
    // that this app does not use. See docs/IMPLEMENTATION_NOTES.md.
    Hive.init(dir);
    registerAdapters();

    final reports = <CorruptionReport>[];

    final settingsFuture = _openBox<AppSettings>(
      BoxNames.settings,
      dir,
      reports,
      onCorruption,
      restoreSettingsFromSnapshot: true,
    );
    final contactsFuture = _openBox<EmergencyContact>(
      BoxNames.contacts,
      dir,
      reports,
      onCorruption,
      restoreContactsFromSnapshot: true,
    );
    final accidentsFuture = _openBox<Accident>(
      BoxNames.accidents,
      dir,
      reports,
      onCorruption,
    );
    final alertsFuture = _openBox<EmergencyAlert>(
      BoxNames.alerts,
      dir,
      reports,
      onCorruption,
    );
    final metaFuture = _openBox<dynamic>(
      BoxNames.meta,
      dir,
      reports,
      onCorruption,
    );

    final results = await Future.wait<Object>([
      settingsFuture,
      contactsFuture,
      accidentsFuture,
      alertsFuture,
      metaFuture,
    ]);

    final ids = IdGenerator();
    final db = AppDatabase._(
      directory: dir,
      settingsBox: results[0] as Box<AppSettings>,
      contactsBox: results[1] as Box<EmergencyContact>,
      accidentsBox: results[2] as Box<Accident>,
      alertsBox: results[3] as Box<EmergencyAlert>,
      metaBox: results[4] as Box<dynamic>,
      ids: ids,
      recoveredBoxes: reports,
    );

    await db.meta.ensureInstallId(ids);

    // Schema migration runs before any repository reads the boxes. It backs up
    // the .hive files first and keeps the backup if a step fails (docs/01 §14).
    db.migrationResult = await MigrationRunner(db).run();

    // Phase 3 safety net for Hive's *silent* crash recovery: a dropped trailing
    // frame does not make openBox throw, so the corruption path above never
    // runs. Restore missing settings/contacts from the native snapshot before
    // the emergency path can read them.
    db.snapshotReconcile = await SnapshotReconciler(dir).reconcile(
      settingsBox: db._settingsBox,
      contactsBox: db._contactsBox,
    );

    // If the previous process died, this stays false until close().
    await db.meta.setCleanShutdown(false);

    if (openDeferred) {
      await db.openDeferredBoxes(onCorruption: onCorruption);
    }

    return db;
  }

  /// Opens trips and the lazy log box after the first frame.
  ///
  /// A failure here must not stop the app: trips/history are simply empty for
  /// this run and the error is reported.
  Future<void> openDeferredBoxes({
    void Function(CorruptionReport report)? onCorruption,
  }) async {
    if (_tripsBox == null) {
      try {
        _tripsBox = await _openBox<Trip>(
          BoxNames.trips,
          directory,
          recoveredBoxes,
          onCorruption,
        );
      } catch (_) {
        // History is optional for starting; keep the app usable.
      }
    }
    if (_logBox == null) {
      try {
        _logBox = await Hive.openLazyBox<LogEntry>(
          BoxNames.log,
          compactionStrategy: _compactWhenDeleted,
        );
      } catch (_) {
        try {
          final quarantine = await _quarantine(BoxNames.log, directory);
          _logBox = await Hive.openLazyBox<LogEntry>(
            BoxNames.log,
            compactionStrategy: _compactWhenDeleted,
          );
          recoveredBoxes.add(
            CorruptionReport(
              boxName: BoxNames.log,
              error: 'log box failed to open',
              quarantinedPath: quarantine,
            ),
          );
        } catch (_) {
          // Logs are best-effort.
        }
      }
    }
  }

  /// Opens the optional raw debug-window box. Call only when
  /// `AppSettings.debugLogging` is true.
  Future<void> openDebugWindowsBox() async {
    if (_debugWindowsBox != null) return;
    try {
      _debugWindowsBox = await Hive.openLazyBox<DebugWindow>(
        BoxNames.debugWindows,
        compactionStrategy: _compactWhenDeleted,
      );
    } catch (_) {
      final quarantine = await _quarantine(BoxNames.debugWindows, directory);
      _debugWindowsBox = await Hive.openLazyBox<DebugWindow>(
        BoxNames.debugWindows,
        compactionStrategy: _compactWhenDeleted,
      );
      recoveredBoxes.add(
        CorruptionReport(
          boxName: BoxNames.debugWindows,
          error: 'debug windows box failed to open',
          quarantinedPath: quarantine,
        ),
      );
    }
  }

  /// Flushes every open box to disk.
  Future<void> flush() async {
    if (_closed) return;
    await Hive.flush();
  }

  /// Marks a clean shutdown and closes every box.
  Future<void> close({bool clean = true}) async {
    if (_closed) return;
    _closed = true;
    if (clean) {
      try {
        await meta.setCleanShutdown(true);
      } catch (_) {
        // A failing meta write must not prevent closing.
      }
    }
    await Hive.close();
  }

  /// True when a synced table contains a row newer than its last successful
  /// push watermark. Used only by the sign-out warning; it never blocks the
  /// emergency path.
  ///
  /// If the deferred trips box has not opened yet, the result is conservative
  /// (`true`) because pending history cannot be ruled out.
  bool get hasUnsyncedLocalData {
    bool newerThanWatermark(String table, Iterable<int> updatedAt) {
      final watermark = meta.lastPushAtMsFor(table);
      for (final value in updatedAt) {
        if (value > watermark) return true;
      }
      return false;
    }

    if (newerThanWatermark(
      'emergency_contacts',
      _contactsBox.values.map((row) => row.updatedAt),
    )) {
      return true;
    }
    if (newerThanWatermark(
      'accidents',
      _accidentsBox.values.map((row) => row.updatedAt),
    )) {
      return true;
    }
    if (newerThanWatermark(
      'emergency_alerts',
      _alertsBox.values.map((row) => row.updatedAt),
    )) {
      return true;
    }

    final trips = _tripsBox;
    if (trips == null) return true;
    return newerThanWatermark(
        'trips', trips.values.map((row) => row.updatedAt));
  }

  /// Clears all local user data (used by sign-out / account switch).
  ///
  /// The meta box is cleared too, then the install id is recreated so the
  /// device remains identifiable locally. Never called by the emergency path.
  Future<void> clearAllData() async {
    await Future.wait([
      _settingsBox.clear(),
      _contactsBox.clear(),
      _accidentsBox.clear(),
      _alertsBox.clear(),
      _metaBox.clear(),
      if (_tripsBox != null) _tripsBox!.clear(),
      if (_logBox != null) _logBox!.clear(),
      if (_debugWindowsBox != null) _debugWindowsBox!.clear(),
    ]);
    await meta.ensureInstallId(ids);
    await meta.setSchemaVersion(currentSchemaVersion);
  }

  /// Registers every generated adapter exactly once.
  static bool _adaptersRegistered = false;

  static void registerAdapters() {
    if (_adaptersRegistered) return;

    // Keep the generic type on every registration. Registering through a
    // `TypeAdapter<dynamic>` list erases the type and makes Hive use the first
    // adapter for every value.
    void register<T>(TypeAdapter<T> adapter) {
      if (!Hive.isAdapterRegistered(adapter.typeId)) {
        Hive.registerAdapter<T>(adapter);
      }
    }

    // Models (typeIds 1–7).
    register(AppSettingsAdapter());
    register(EmergencyContactAdapter());
    register(TripAdapter());
    register(AccidentAdapter());
    register(EmergencyAlertAdapter());
    register(LogEntryAdapter());
    register(DebugWindowAdapter());
    // Enums (typeIds 20–32).
    register(TripStatusAdapter());
    register(EventClassAdapter());
    register(SeverityAdapter());
    register(DetectionSourceAdapter());
    register(LocationSourceAdapter());
    register(AccidentStatusAdapter());
    register(TriggerReasonAdapter());
    register(AlertSummaryAdapter());
    register(AlertChannelAdapter());
    register(AlertKindAdapter());
    register(AlertStatusAdapter());
    register(AlertPolicyAdapter());
    register(LogLevelAdapter());

    _adaptersRegistered = true;
  }

  static Future<Box<T>> _openBox<T>(
    String name,
    String directory,
    List<CorruptionReport> reports,
    void Function(CorruptionReport report)? onCorruption, {
    bool restoreSettingsFromSnapshot = false,
    bool restoreContactsFromSnapshot = false,
  }) async {
    try {
      return await Hive.openBox<T>(
        name,
        compactionStrategy: _compactWhenDeleted,
      );
    } catch (error) {
      final quarantinedPath = await _quarantine(name, directory);
      var restored = false;
      var memoryFallback = false;

      Box<T> box;
      try {
        box = await Hive.openBox<T>(
          name,
          compactionStrategy: _compactWhenDeleted,
        );
      } catch (_) {
        // Last resort: an in-memory box keeps the app running even if the
        // directory is unwritable. Data will not survive this run.
        box = await Hive.openBox<T>(name, bytes: Uint8List(0));
        memoryFallback = true;
      }

      if (restoreSettingsFromSnapshot) {
        restored = await _restoreSettings(box as Box<AppSettings>, directory);
      } else if (restoreContactsFromSnapshot) {
        restored =
            await _restoreContacts(box as Box<EmergencyContact>, directory);
      }

      final report = CorruptionReport(
        boxName: name,
        error: error.toString(),
        quarantinedPath: quarantinedPath,
        restoredFromSnapshot: restored,
        usedMemoryFallback: memoryFallback,
      );
      reports.add(report);
      onCorruption?.call(report);
      return box;
    }
  }

  static Future<bool> _restoreSettings(Box<AppSettings> box, String dir) async {
    try {
      final snapshot = await EmergencySnapshotReader(dir).read();
      final settings = EmergencySnapshotReader.settingsFrom(snapshot);
      if (settings == null) return false;
      await box.put(SettingsKeys.singleton, settings);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _restoreContacts(
    Box<EmergencyContact> box,
    String dir,
  ) async {
    try {
      final snapshot = await EmergencySnapshotReader(dir).read();
      final contacts = EmergencySnapshotReader.contactsFrom(snapshot);
      if (contacts.isEmpty) return false;
      await box.putAll({for (final c in contacts) c.id: c});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Renames a corrupt box file (and its sidecar files) to
  /// `*.corrupt-<epochMs>`. Returns the first renamed path, if any.
  static Future<String?> _quarantine(String name, String directory) async {
    final base = name.toLowerCase();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    String? firstRenamed;

    for (final extension in const ['.hive', '.hivec', '.lock']) {
      final file = File(p.join(directory, '$base$extension'));
      if (!await file.exists()) continue;

      final target = p.join(directory, '$base.corrupt-$timestamp$extension');
      try {
        await file.rename(target);
        firstRenamed ??= target;
      } catch (_) {
        // If renaming fails, deleting is better than refusing to start.
        try {
          await file.delete();
        } catch (_) {
          // Ignore: the following open attempt reports the real error.
        }
      }
    }
    return firstRenamed;
  }
}
