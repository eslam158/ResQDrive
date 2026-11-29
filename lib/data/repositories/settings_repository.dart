import 'dart:async';

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../db/storage_keys.dart';
import '../models/app_settings.dart';
import '../util/time.dart';

/// Owns the singleton settings record (docs/04 §1).
///
/// `current` is synchronous because the emergency path must never wait for the
/// database. All writes go through one [SerialQueue] and always refresh
/// `updatedAt`.
class SettingsRepository {
  SettingsRepository(this._db) : _queue = SerialQueue();

  final AppDatabase _db;
  final SerialQueue _queue;

  Box<AppSettings> get _box => _db.settingsBox;

  /// Current settings, in memory. Falls back to defaults if the box is empty.
  AppSettings get current =>
      _box.get(SettingsKeys.singleton) ?? AppSettings(updatedAt: nowMs());

  /// Emits the current value immediately, then after every write.
  Stream<AppSettings> watch() async* {
    yield current;
    await for (final _ in _box.watch()) {
      yield current;
    }
  }

  /// Writes the documented defaults on the first start after install.
  Future<void> ensureDefaults() async {
    if (_box.get(SettingsKeys.singleton) != null) return;
    await _queue.run(() async {
      if (_box.get(SettingsKeys.singleton) != null) return;
      await _box.put(SettingsKeys.singleton, AppSettings(updatedAt: nowMs()));
    });
  }

  /// Applies [change] and persists the result with a new `updatedAt`.
  Future<void> update(AppSettings Function(AppSettings) change) {
    return _queue.run(() async {
      final next = _normalize(change(current));
      await _box.put(SettingsKeys.singleton, next.copyWith(updatedAt: nowMs()));
    });
  }

  static AppSettings _normalize(AppSettings settings) => settings.copyWith(
        countdownSec: settings.countdownSec.clamp(5, 30).toInt(),
        detectionThreshold:
            settings.detectionThreshold.clamp(0.0, 1.0).toDouble(),
        immediateAlertThreshold:
            settings.immediateAlertThreshold.clamp(0.0, 1.0).toDouble(),
      );
}
