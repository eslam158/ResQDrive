import 'package:hive_ce/hive_ce.dart';

import '../util/ids.dart';

/// Meta keys (docs/03_DATA_MODELS.md).
class MetaKeys {
  MetaKeys._();

  static const String schemaVersion = 'schemaVersion';
  static const String installId = 'installId';
  static const String activeTripId = 'activeTripId';
  static const String lastCleanupAt = 'lastCleanupAt';
  static const String cleanShutdown = 'cleanShutdown';
  static const String nativeOutboxCursor = 'nativeOutboxCursor';

  // Sync keys.
  static const String ownerUserId = 'ownerUserId';
  static const String lastPushAtMs = 'lastPushAtMs';
  static const String lastPullCursor = 'lastPullCursor';
  static const String lastFullRestoreAt = 'lastFullRestoreAt';
  static const String lastSyncOkAt = 'lastSyncOkAt';
}

/// Typed access to the plain key/value `metaBox`.
///
/// Meta is device-only and never synced (docs/03). The sync bookkeeping keys
/// live here too so a crash between batches resumes safely.
class MetaStore {
  MetaStore(this._box);

  final Box<dynamic> _box;

  int get schemaVersion => _asInt(_box.get(MetaKeys.schemaVersion)) ?? 0;

  Future<void> setSchemaVersion(int value) =>
      _box.put(MetaKeys.schemaVersion, value);

  String? get installId {
    final value = _box.get(MetaKeys.installId);
    return value is String && value.isNotEmpty ? value : null;
  }

  /// Creates the install id once, on the first start after install.
  Future<String> ensureInstallId(IdGenerator ids) async {
    final existing = installId;
    if (existing != null) return existing;
    final created = ids.v4();
    await _box.put(MetaKeys.installId, created);
    return created;
  }

  String? get activeTripId {
    final value = _box.get(MetaKeys.activeTripId);
    return value is String && value.isNotEmpty ? value : null;
  }

  Future<void> setActiveTripId(String? id) => id == null
      ? _box.delete(MetaKeys.activeTripId)
      : _box.put(MetaKeys.activeTripId, id);

  int get lastCleanupAt => _asInt(_box.get(MetaKeys.lastCleanupAt)) ?? 0;

  Future<void> setLastCleanupAt(int value) =>
      _box.put(MetaKeys.lastCleanupAt, value);

  bool get cleanShutdown => _box.get(MetaKeys.cleanShutdown) == true;

  Future<void> setCleanShutdown(bool value) =>
      _box.put(MetaKeys.cleanShutdown, value);

  int get nativeOutboxCursor =>
      _asInt(_box.get(MetaKeys.nativeOutboxCursor)) ?? 0;

  Future<void> setNativeOutboxCursor(int value) =>
      _box.put(MetaKeys.nativeOutboxCursor, value);

  String? get ownerUserId {
    final value = _box.get(MetaKeys.ownerUserId);
    return value is String && value.isNotEmpty ? value : null;
  }

  Future<void> setOwnerUserId(String? userId) => userId == null
      ? _box.delete(MetaKeys.ownerUserId)
      : _box.put(MetaKeys.ownerUserId, userId);

  /// Per-table push watermark (`updatedAt` of the last successfully pushed
  /// row). A table missing from the map means "never pushed".
  Map<String, int> get lastPushAtMs {
    final raw = _box.get(MetaKeys.lastPushAtMs);
    if (raw is! Map) return <String, int>{};
    final result = <String, int>{};
    raw.forEach((key, value) {
      final intValue = _asInt(value);
      if (key is String && intValue != null) result[key] = intValue;
    });
    return result;
  }

  int lastPushAtMsFor(String table) => lastPushAtMs[table] ?? 0;

  Future<void> setLastPushAtMs(String table, int value) async {
    final next = Map<String, int>.from(lastPushAtMs)..[table] = value;
    await _box.put(MetaKeys.lastPushAtMs, next);
  }

  /// Per-table pull cursor (the server's `server_updated_at` ISO string).
  Map<String, String> get lastPullCursor {
    final raw = _box.get(MetaKeys.lastPullCursor);
    if (raw is! Map) return <String, String>{};
    final result = <String, String>{};
    raw.forEach((key, value) {
      if (key is String && value is String) result[key] = value;
    });
    return result;
  }

  String? lastPullCursorFor(String table) => lastPullCursor[table];

  Future<void> setLastPullCursor(String table, String value) async {
    final next = Map<String, String>.from(lastPullCursor)..[table] = value;
    await _box.put(MetaKeys.lastPullCursor, next);
  }

  /// Forgets every pull cursor so the next pull is a full one (restore).
  Future<void> clearPullCursors() => _box.delete(MetaKeys.lastPullCursor);

  /// Forgets every push watermark (used after a full restore changes rows).
  Future<void> clearPushWatermarks() => _box.delete(MetaKeys.lastPushAtMs);

  int? get lastFullRestoreAt => _asInt(_box.get(MetaKeys.lastFullRestoreAt));

  Future<void> setLastFullRestoreAt(int? value) => value == null
      ? _box.delete(MetaKeys.lastFullRestoreAt)
      : _box.put(MetaKeys.lastFullRestoreAt, value);

  int? get lastSyncOkAt => _asInt(_box.get(MetaKeys.lastSyncOkAt));

  Future<void> setLastSyncOkAt(int? value) => value == null
      ? _box.delete(MetaKeys.lastSyncOkAt)
      : _box.put(MetaKeys.lastSyncOkAt, value);

  /// Removes all cloud-account bookkeeping, used by sign-out / account switch.
  Future<void> clearSyncState() async {
    await _box.deleteAll([
      MetaKeys.ownerUserId,
      MetaKeys.lastPushAtMs,
      MetaKeys.lastPullCursor,
      MetaKeys.lastFullRestoreAt,
      MetaKeys.lastSyncOkAt,
    ]);
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }
}
