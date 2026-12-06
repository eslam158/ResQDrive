import '../db/app_database.dart';
import '../db/storage_keys.dart';
import '../models/models.dart';

/// Cloud table names and the push order (docs/06 §5).
///
/// This lives in the data layer so both the local store and the sync mapper
/// use one spelling. It contains no Supabase code.
class SyncTables {
  SyncTables._();

  static const String settings = 'app_settings';
  static const String contacts = 'emergency_contacts';
  static const String accidents = 'accidents';
  static const String alerts = 'emergency_alerts';
  static const String trips = 'trips';

  /// Push order from docs/06 §5.
  static const List<String> pushOrder = <String>[
    settings,
    contacts,
    accidents,
    alerts,
    trips,
  ];

  /// The first group restored before the emergency snapshot is rewritten.
  static const List<String> restoreFirst = <String>[settings, contacts];

  static const List<String> all = pushOrder;
}

/// Local Hive access used only by the sync engine.
///
/// It deliberately returns models, never boxes, and contains no Supabase or
/// sync-service import. The emergency path never calls it.
class SyncStore {
  SyncStore(this._db);

  final AppDatabase _db;

  // ---------- raw rows (tombstones included) ----------

  List<AppSettings> rawSettings() => <AppSettings>[_db.settingsBox.get(
        SettingsKeys.singleton,
      ) ??
          AppSettings()];

  List<EmergencyContact> rawContacts() =>
      List<EmergencyContact>.of(_db.contactsBox.values);

  List<Accident> rawAccidents() =>
      List<Accident>.of(_db.accidentsBox.values);

  List<EmergencyAlert> rawAlerts() =>
      List<EmergencyAlert>.of(_db.alertsBox.values);

  List<Trip> rawTrips() {
    final box = _db.tripsBoxOrNull;
    return box == null ? const <Trip>[] : List<Trip>.of(box.values);
  }

  List<Object> rawRows(String table) {
    switch (table) {
      case SyncTables.settings:
        return rawSettings();
      case SyncTables.contacts:
        return rawContacts();
      case SyncTables.accidents:
        return rawAccidents();
      case SyncTables.alerts:
        return rawAlerts();
      case SyncTables.trips:
        return rawTrips();
      default:
        return const <Object>[];
    }
  }

  /// LWW helper; returns `null` when the row does not exist locally.
  int? localUpdatedAt(String table, String id) {
    switch (table) {
      case SyncTables.settings:
        return _db.settingsBox.get(SettingsKeys.singleton)?.updatedAt;
      case SyncTables.contacts:
        return _db.contactsBox.get(id)?.updatedAt;
      case SyncTables.accidents:
        return _db.accidentsBox.get(id)?.updatedAt;
      case SyncTables.alerts:
        return _db.alertsBox.get(id)?.updatedAt;
      case SyncTables.trips:
        return _db.tripsBoxOrNull?.get(id)?.updatedAt;
      default:
        return null;
    }
  }

  // ---------- writes (pull/restore only) ----------

  Future<void> putSettings(AppSettings settings) =>
      _db.settingsBox.put(SettingsKeys.singleton, settings);

  Future<void> putContacts(Iterable<EmergencyContact> rows) async {
    if (rows.isEmpty) return;
    await _db.contactsBox.putAll({for (final row in rows) row.id: row});
  }

  Future<void> putAccidents(Iterable<Accident> rows) async {
    if (rows.isEmpty) return;
    await _db.accidentsBox.putAll({for (final row in rows) row.id: row});
  }

  Future<void> putAlerts(Iterable<EmergencyAlert> rows) async {
    if (rows.isEmpty) return;
    await _db.alertsBox.putAll({for (final row in rows) row.id: row});
  }

  Future<void> putTrips(Iterable<Trip> rows) async {
    if (rows.isEmpty) return;
    final box = _db.tripsBoxOrNull;
    if (box == null) return;
    await box.putAll({for (final row in rows) row.id: row});
  }

  Future<void> putModels(String table, Iterable<Object> rows) async {
    switch (table) {
      case SyncTables.settings:
        for (final row in rows) {
          if (row is AppSettings) await putSettings(row);
        }
      case SyncTables.contacts:
        await putContacts(rows.whereType<EmergencyContact>());
      case SyncTables.accidents:
        await putAccidents(rows.whereType<Accident>());
      case SyncTables.alerts:
        await putAlerts(rows.whereType<EmergencyAlert>());
      case SyncTables.trips:
        await putTrips(rows.whereType<Trip>());
    }
  }

  /// Hard-deletes tombstones whose `updatedAt` is covered by the push
  /// watermark. Safe: the watermark only advances after a successful batch.
  Future<void> hardDeletePushedTombstones(String table) async {
    final watermark = watermarkFor(table);
    final ids = <dynamic>[];
    switch (table) {
      case SyncTables.contacts:
        for (final row in rawContacts()) {
          if (row.deletedAt != null && row.updatedAt <= watermark) {
            ids.add(row.id);
          }
        }
        if (ids.isNotEmpty) await _db.contactsBox.deleteAll(ids);
      case SyncTables.accidents:
        for (final row in rawAccidents()) {
          if (row.deletedAt != null && row.updatedAt <= watermark) {
            ids.add(row.id);
          }
        }
        if (ids.isNotEmpty) await _db.accidentsBox.deleteAll(ids);
      case SyncTables.alerts:
        for (final row in rawAlerts()) {
          if (row.deletedAt != null && row.updatedAt <= watermark) {
            ids.add(row.id);
          }
        }
        if (ids.isNotEmpty) await _db.alertsBox.deleteAll(ids);
      case SyncTables.trips:
        final box = _db.tripsBoxOrNull;
        if (box == null) return;
        for (final row in box.values) {
          if (row.deletedAt != null && row.updatedAt <= watermark) {
            ids.add(row.id);
          }
        }
        if (ids.isNotEmpty) await box.deleteAll(ids);
    }
  }

  // ---------- sync bookkeeping ----------

  int watermarkFor(String table) => _db.meta.lastPushAtMsFor(table);

  Future<void> setWatermark(String table, int value) =>
      _db.meta.setLastPushAtMs(table, value);

  String? pullCursorFor(String table) => _db.meta.lastPullCursorFor(table);

  Future<void> setPullCursor(String table, String cursor) =>
      _db.meta.setLastPullCursor(table, cursor);

  Future<void> clearPullCursors() => _db.meta.clearPullCursors();

  Future<void> clearPushWatermarks() => _db.meta.clearPushWatermarks();

  int? get lastSyncOkAt => _db.meta.lastSyncOkAt;

  Future<void> setLastSyncOkAt(int? value) => _db.meta.setLastSyncOkAt(value);

  int? get lastFullRestoreAt => _db.meta.lastFullRestoreAt;

  Future<void> setLastFullRestoreAt(int? value) =>
      _db.meta.setLastFullRestoreAt(value);

  // ---------- derived state ----------

  /// True while an accident is in countdown/detected or any alert is pending.
  /// Sync must be deferred until the emergency finishes (docs/06 §5).
  bool get emergencyBusy {
    for (final accident in _db.accidentsBox.values) {
      if (!accident.isDeleted && accident.isCountdownActive) return true;
    }
    for (final alert in _db.alertsBox.values) {
      if (!alert.isDeleted && alert.isPending) return true;
    }
    return false;
  }

  /// True when this phone already holds synced user data (used to decide
  /// between a first full restore and an incremental sync).
  bool get hasUserRows =>
      _db.contactsBox.values.any((row) => !row.isDeleted) ||
      _db.accidentsBox.values.any((row) => !row.isDeleted) ||
      _db.alertsBox.values.any((row) => !row.isDeleted) ||
      (_db.tripsBoxOrNull?.values.any((row) => !row.isDeleted) ?? false);

  /// Rows newer than their per-table push watermark, tombstones included.
  int dirtyCount() {
    int count = 0;
    for (final table in SyncTables.all) {
      final watermark = watermarkFor(table);
      for (final row in rawRows(table)) {
        final updatedAt = rowUpdatedAt(row);
        if (updatedAt > watermark) count++;
      }
    }
    return count;
  }

  static int rowUpdatedAt(Object row) {
    if (row is AppSettings) return row.updatedAt;
    if (row is EmergencyContact) return row.updatedAt;
    if (row is Accident) return row.updatedAt;
    if (row is EmergencyAlert) return row.updatedAt;
    if (row is Trip) return row.updatedAt;
    return 0;
  }
}
