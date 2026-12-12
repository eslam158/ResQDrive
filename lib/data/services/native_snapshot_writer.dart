import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/serial_queue.dart';
import '../db/storage_keys.dart';
import '../models/app_settings.dart';
import '../models/emergency_contact.dart';
import '../util/time.dart';

/// Writes `emergency_snapshot.json` for the native emergency path (docs/04 §6).
///
/// The native service reads this file when Flutter/Hive is not available, so it
/// must always contain the latest active contacts and the settings the SMS
/// composer needs. Writes are serialized and atomic: the payload goes to a
/// `.tmp` file first and is then renamed over the real file.
///
/// On Windows a rename over an existing file is not atomic (and can fail), so
/// the existing file is deleted before the retry. That tiny gap is the one
/// documented platform deviation; the native reader is defensive and falls
/// back to the last complete snapshot.
class NativeSnapshotWriter {
  NativeSnapshotWriter(
    this.directory, {
    int Function()? clock,
  })  : _clock = clock ?? nowMs,
        _queue = SerialQueue();

  static const int formatVersion = 1;

  final String directory;
  final int Function() _clock;
  final SerialQueue _queue;

  /// Rewrites the snapshot from [settings] and [contacts].
  ///
  /// Only active, non-deleted contacts with a phone number are written, sorted
  /// by priority. The returned map is the exact JSON payload (handy for tests).
  Future<Map<String, dynamic>> write({
    required AppSettings settings,
    required List<EmergencyContact> contacts,
  }) {
    return _queue.run(() async {
      final payload = buildPayload(
        settings: settings,
        contacts: contacts,
        writtenAt: _clock(),
      );

      final dir = Directory(directory);
      if (!await dir.exists()) await dir.create(recursive: true);

      final targetPath = p.join(directory, NativeFiles.emergencySnapshot);
      final tempPath = '$targetPath.tmp';
      final json = jsonEncode(payload);
      await File(tempPath).writeAsString(json, flush: true);

      try {
        await File(tempPath).rename(targetPath);
      } on FileSystemException {
        // Only Windows needs the delete-before-rename fallback; POSIX
        // rename-over-existing is already atomic and must never be split.
        if (!Platform.isWindows) rethrow;
        final target = File(targetPath);
        if (await target.exists()) await target.delete();
        await File(tempPath).rename(targetPath);
      }

      return payload;
    });
  }

  /// Deletes the snapshot (and a leftover `.tmp`) during sign-out/account wipe.
  ///
  /// Deleting is deliberately not silent: if the old snapshot survived, the
  /// startup reconciler could restore contacts for the signed-out account.
  /// Runs through the same queue as [write] so it cannot race a pending write.
  Future<void> delete() {
    return _queue.run(() async {
      for (final name in <String>[
        NativeFiles.emergencySnapshot,
        '${NativeFiles.emergencySnapshot}.tmp',
      ]) {
        final file = File(p.join(directory, name));
        if (await file.exists()) await file.delete();
      }
    });
  }

  /// Builds the docs/04 §6 payload without touching the disk.
  static Map<String, dynamic> buildPayload({
    required AppSettings settings,
    required List<EmergencyContact> contacts,
    required int writtenAt,
  }) {
    final active = contacts
        .where((contact) =>
            !contact.isDeleted &&
            contact.isActive &&
            contact.phoneE164.isNotEmpty)
        .toList(growable: false)
      ..sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        if (byPriority != 0) return byPriority;
        final byCreated = a.createdAt.compareTo(b.createdAt);
        if (byCreated != 0) return byCreated;
        return a.id.compareTo(b.id);
      });

    return <String, dynamic>{
      'version': formatVersion,
      'writtenAt': writtenAt,
      'settings': <String, dynamic>{
        'countdownSec': settings.countdownSec,
        'alertPolicy': settings.alertPolicy.code,
        'immediateAlertThreshold': settings.immediateAlertThreshold,
        'maxRetries': settings.maxRetries,
        'autoCallEmergency': settings.autoCallEmergency,
        'sendCancellationUpdate': settings.sendCancellationUpdate,
        'userDisplayName': settings.userDisplayName,
        'languageCode': settings.languageCode,
      },
      'contacts': <Map<String, dynamic>>[
        for (final contact in active)
          <String, dynamic>{
            'id': contact.id,
            'name': contact.name,
            'phoneE164': contact.phoneE164,
            'priority': contact.priority,
          },
      ],
    };
  }
}
