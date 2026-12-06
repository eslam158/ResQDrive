import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../models/log_entry.dart';
import '../util/time.dart';

/// Owns the diagnostic log ring buffer (docs/01 §12, docs/03).
///
/// The log box is a `LazyBox`, opened after the first frame, and is
/// best-effort: when it is not open every method is a no-op instead of an
/// error. Logs are device-only, never synced, and must never contain phone
/// numbers, coordinates or tokens.
///
/// Retention is 500 entries / 14 days. [add] trims by count immediately;
/// [trim] also removes old entries (called at startup and by cleanup).
class LogRepository {
  LogRepository(
    this._db, {
    int maxEntries = 500,
    Duration maxAge = const Duration(days: 14),
    int Function()? clock,
  })  : _maxEntries = maxEntries,
        _maxAgeMs = maxAge.inMilliseconds,
        _clock = clock ?? nowMs,
        _queue = SerialQueue();

  final AppDatabase _db;
  final int _maxEntries;
  final int _maxAgeMs;
  final int Function() _clock;
  final SerialQueue _queue;

  LazyBox<LogEntry>? get _box => _db.logBox;

  /// Appends one entry and trims the buffer to [maxEntries].
  ///
  /// Returns the written entry, or `null` when the log box is not open.
  Future<LogEntry?> add(
    String tag,
    String message, {
    LogLevel level = LogLevel.info,
    String? accidentId,
  }) {
    return _queue.run(() async {
      final box = _box;
      if (box == null) return null;

      final now = _clock();
      final entry = LogEntry(
        id: _db.ids.v7(),
        at: now,
        level: level,
        tag: tag,
        message: message,
        accidentId: accidentId,
      );
      await box.put(entry.id, entry);
      if (box.length > _maxEntries) {
        await _trimLocked(box, now);
      }
      return entry;
    });
  }

  /// Removes entries older than [maxAge] and keeps only the newest
  /// [maxEntries]. Returns how many entries were removed.
  Future<int> trim({int? nowMs}) {
    return _queue.run(() async {
      final box = _box;
      if (box == null) return 0;
      return _trimLocked(box, nowMs ?? _clock());
    });
  }

  /// Every non-empty entry, oldest first.
  Future<List<LogEntry>> all() {
    return _queue.run(() async {
      final entries = await _loadAll();
      entries.sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        if (byTime != 0) return byTime;
        return a.id.compareTo(b.id);
      });
      return List<LogEntry>.unmodifiable(entries);
    });
  }

  /// The newest [limit] entries, newest first.
  Future<List<LogEntry>> recent({int limit = 500}) {
    return _queue.run(() async {
      if (limit <= 0) return const <LogEntry>[];
      final entries = await _loadAll();
      entries.sort((a, b) {
        final byTime = b.at.compareTo(a.at);
        if (byTime != 0) return byTime;
        return b.id.compareTo(a.id);
      });
      return List<LogEntry>.unmodifiable(
        entries.length <= limit ? entries : entries.sublist(0, limit),
      );
    });
  }

  /// Deletes every log entry.
  Future<void> clear() {
    return _queue.run(() async {
      await _box?.clear();
    });
  }

  Future<List<LogEntry>> _loadAll() async {
    final box = _box;
    if (box == null) return <LogEntry>[];
    final entries = <LogEntry>[];
    for (final key in box.keys) {
      final entry = await box.get(key);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  /// Must be called from inside [_queue].
  Future<int> _trimLocked(LazyBox<LogEntry> box, int now) async {
    final keys = box.keys.toList(growable: false);
    if (keys.isEmpty) return 0;

    final loaded = <(dynamic, LogEntry)>[];
    for (final key in keys) {
      final entry = await box.get(key);
      if (entry != null) loaded.add((key, entry));
    }
    if (loaded.isEmpty) return 0;

    final expiredKeys = <dynamic>{
      for (final (key, entry) in loaded)
        if (now - entry.at > _maxAgeMs) key,
    };

    final remaining = loaded
        .where((item) => !expiredKeys.contains(item.$1))
        .toList(growable: false)
      ..sort((a, b) {
        final byTime = a.$2.at.compareTo(b.$2.at);
        if (byTime != 0) return byTime;
        return a.$2.id.compareTo(b.$2.id);
      });

    final overflow = remaining.length > _maxEntries
        ? remaining.sublist(0, remaining.length - _maxEntries)
        : const <(dynamic, LogEntry)>[];

    final toDelete = <dynamic>{
      ...expiredKeys,
      for (final (key, _) in overflow) key,
    };
    if (toDelete.isEmpty) return 0;

    await box.deleteAll(toDelete);
    if (toDelete.length > 20) await box.compact();
    return toDelete.length;
  }
}
