import 'dart:async';

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../db/storage_keys.dart';
import '../models/app_settings.dart';
import '../util/time.dart';

/// Public settings contract (docs/04 §1).
///
/// `current` is synchronous because the emergency path must never wait for the
/// database. The factory keeps the existing `SettingsRepository(db)` call sites
/// working; the Hive implementation is [HiveSettingsRepository].
abstract interface class SettingsRepository {
  factory SettingsRepository(AppDatabase db, {void Function()? onChanged}) =
      HiveSettingsRepository;

  /// Current settings, in memory. Falls back to defaults if the box is empty.
  AppSettings get current;

  /// Emits the current value immediately, then after every write.
  Stream<AppSettings> watch();

  /// Writes the documented defaults on the first start after install.
  Future<void> ensureDefaults();

  /// Applies [change] and persists the result with a new `updatedAt`.
  Future<void> update(AppSettings Function(AppSettings) change);
}

/// Hive-backed [SettingsRepository] (docs/04 §1).
///
/// All writes go through one [SerialQueue] and always refresh `updatedAt`.
class HiveSettingsRepository implements SettingsRepository {
  HiveSettingsRepository(this._db, {void Function()? onChanged})
      : _queue = SerialQueue(),
        _onChanged = onChanged;

  final AppDatabase _db;
  final SerialQueue _queue;

  /// Called after every persisted write so the caller can refresh the native
  /// snapshot (docs/04 §6). It must never block or throw into the write path.
  final void Function()? _onChanged;

  Box<AppSettings> get _box => _db.settingsBox;

  /// Current settings, in memory. Falls back to defaults if the box is empty.
  @override
  AppSettings get current =>
      _box.get(SettingsKeys.singleton) ?? AppSettings(updatedAt: nowMs());

  /// Emits the current value immediately, then after every write.
  @override
  Stream<AppSettings> watch() async* {
    yield current;
    await for (final _ in _box.watch()) {
      yield current;
    }
  }

  /// Writes the documented defaults on the first start after install.
  @override
  Future<void> ensureDefaults() async {
    if (_box.get(SettingsKeys.singleton) != null) return;
    await _queue.run(() async {
      if (_box.get(SettingsKeys.singleton) != null) return;
      await _box.put(SettingsKeys.singleton, AppSettings(updatedAt: nowMs()));
      _onChanged?.call();
    });
  }

  /// Applies [change] and persists the result with a new `updatedAt`.
  @override
  Future<void> update(AppSettings Function(AppSettings) change) {
    return _queue.run(() async {
      final next = _normalize(change(current));
      await _box.put(SettingsKeys.singleton, next.copyWith(updatedAt: nowMs()));
      _onChanged?.call();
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
