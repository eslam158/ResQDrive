import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../util/time.dart';

/// One schema step. It must be idempotent and append-only (docs/01 §14).
typedef MigrationStep = Future<void> Function(AppDatabase db);

/// Result of one [MigrationRunner.run] call.
class MigrationResult {
  const MigrationResult({
    required this.fromVersion,
    required this.toVersion,
    this.backupPath,
    this.backupKept = false,
    this.error,
  });

  final int fromVersion;
  final int toVersion;
  final String? backupPath;
  final bool backupKept;
  final Object? error;

  bool get migrated => toVersion > fromVersion;
  bool get failed => error != null;

  @override
  String toString() => 'MigrationResult(from: $fromVersion, to: $toVersion, '
      'migrated: $migrated, failed: $failed, '
      'backupKept: $backupKept, backup: $backupPath)';
}

/// Runs sequential, idempotent schema migrations (docs/01 §14).
///
/// Before the first step the `.hive` files are copied into
/// `migration_backup_v<from>_<timestamp>`. On success the backup is removed; on
/// failure it is kept and the schema version stays at the last successful step,
/// so the app continues in safe mode and the next start can retry.
///
/// A fresh install (`schemaVersion == 0`) is baselined to the target without a
/// backup because there is no user data yet. Downgrades are refused.
class MigrationRunner {
  MigrationRunner(
    this._db, {
    int? targetVersion,
    Map<int, MigrationStep>? steps,
    int Function()? clock,
  })  : targetVersion = targetVersion ?? AppDatabase.currentSchemaVersion,
        steps = steps ?? const <int, MigrationStep>{},
        _clock = clock ?? nowMs,
        _queue = SerialQueue();

  final AppDatabase _db;
  final int targetVersion;
  final Map<int, MigrationStep> steps;
  final int Function() _clock;
  final SerialQueue _queue;

  Future<MigrationResult> run() {
    return _queue.run(() async {
      final from = _db.meta.schemaVersion;

      if (from == targetVersion) {
        return MigrationResult(fromVersion: from, toVersion: from);
      }
      if (from > targetVersion) {
        return MigrationResult(
          fromVersion: from,
          toVersion: from,
          error: StateError(
            'Downgrade from v$from to v$targetVersion is not supported',
          ),
        );
      }
      if (from == 0) {
        await _db.meta.setSchemaVersion(targetVersion);
        return MigrationResult(fromVersion: from, toVersion: targetVersion);
      }

      final missingStep = _firstMissingStep(from);
      if (missingStep != null) {
        return MigrationResult(
          fromVersion: from,
          toVersion: from,
          error: StateError('No migration step from v$missingStep'),
        );
      }

      String backupPath;
      try {
        backupPath = await _backup(from);
      } catch (error) {
        return MigrationResult(
          fromVersion: from,
          toVersion: from,
          error: error,
        );
      }

      var version = from;
      try {
        while (version < targetVersion) {
          final step = steps[version];
          if (step == null) {
            throw StateError('No migration step from v$version');
          }
          await step(_db);
          version++;
          await _db.meta.setSchemaVersion(version);
        }

        try {
          await Directory(backupPath).delete(recursive: true);
        } catch (_) {
          // A leftover backup is harmless.
        }
        return MigrationResult(
          fromVersion: from,
          toVersion: version,
          backupPath: backupPath,
        );
      } catch (error) {
        return MigrationResult(
          fromVersion: from,
          toVersion: version,
          backupPath: backupPath,
          backupKept: true,
          error: error,
        );
      }
    });
  }

  int? _firstMissingStep(int from) {
    for (var version = from; version < targetVersion; version++) {
      if (!steps.containsKey(version)) return version;
    }
    return null;
  }

  Future<String> _backup(int from) async {
    await _db.flush();

    final stamp = _clock();
    final backupDir = Directory(
      p.join(_db.directory, 'migration_backup_v${from}_$stamp'),
    );
    await backupDir.create(recursive: true);

    final source = Directory(_db.directory);
    await for (final entity in source.list(followLinks: false)) {
      if (entity is! File) continue;
      final extension = p.extension(entity.path).toLowerCase();
      if (extension != '.hive' && extension != '.hivec') continue;

      final target = p.join(backupDir.path, p.basename(entity.path));
      try {
        await entity.copy(target);
      } on FileSystemException {
        // Windows may keep a sharing lock on an open Hive file. Reading the
        // bytes works while the file is only held for writing.
        final bytes = await entity.readAsBytes();
        await File(target).writeAsBytes(bytes, flush: true);
      }
    }

    return backupDir.path;
  }
}
