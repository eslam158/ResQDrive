import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../enums/enums.dart';
import '../models/app_settings.dart';
import '../models/emergency_contact.dart';
import '../util/time.dart';
import 'storage_keys.dart';

/// What happened to one box that failed to open.
class CorruptionReport {
  CorruptionReport({
    required this.boxName,
    required this.error,
    this.quarantinedPath,
    this.restoredFromSnapshot = false,
    this.usedMemoryFallback = false,
  });

  final String boxName;
  final String error;
  final String? quarantinedPath;
  final bool restoredFromSnapshot;
  final bool usedMemoryFallback;

  @override
  String toString() {
    final buffer = StringBuffer('box "$boxName" failed to open: $error');
    if (quarantinedPath != null) buffer.write(', quarantined to $quarantinedPath');
    if (restoredFromSnapshot) buffer.write(', restored from emergency snapshot');
    if (usedMemoryFallback) buffer.write(', using in-memory fallback');
    return buffer.toString();
  }
}

/// Reads the native `emergency_snapshot.json` (docs/04 §6).
///
/// It is only used to rebuild settings/contacts after their Hive box was
/// corrupted. Parsing is defensive: a malformed snapshot must never stop the
/// app from starting.
class EmergencySnapshotReader {
  EmergencySnapshotReader(this.directory);

  final String directory;

  Future<Map<String, dynamic>?> read() async {
    try {
      final file = File(p.join(directory, NativeFiles.emergencySnapshot));
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Rebuilds [AppSettings] from the snapshot subset, defaulting the rest.
  static AppSettings? settingsFrom(Map<String, dynamic>? snapshot) {
    if (snapshot == null) return null;
    final raw = snapshot['settings'];
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);

    final countdown = _asInt(map['countdownSec']) ?? 10;
    final settings = AppSettings(
      countdownSec: countdown.clamp(5, 30),
      alertPolicy: AlertPolicy.fromCode(_asInt(map['alertPolicy'])),
      immediateAlertThreshold: _asDouble(map['immediateAlertThreshold']) ?? 0.90,
      maxRetries: _asInt(map['maxRetries']) ?? 8,
      sendCancellationUpdate: _asBool(map['sendCancellationUpdate']) ?? true,
      userDisplayName: _asString(map['userDisplayName']),
      languageCode: _asString(map['languageCode']) ?? 'ar',
      updatedAt: nowMs(),
    );
    return settings;
  }

  /// Rebuilds the active contacts from the snapshot list.
  static List<EmergencyContact> contactsFrom(Map<String, dynamic>? snapshot) {
    if (snapshot == null) return const [];
    final raw = snapshot['contacts'];
    if (raw is! List) return const [];

    final now = nowMs();
    final contacts = <EmergencyContact>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = _asString(map['id']);
      final name = _asString(map['name']);
      final phone = _asString(map['phoneE164']);
      final priority = _asInt(map['priority']);
      if (id == null || name == null || phone == null || priority == null) {
        continue;
      }
      contacts.add(
        EmergencyContact(
          id: id,
          name: name,
          phoneE164: phone,
          phoneDisplay: phone,
          priority: priority,
          isActive: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    contacts.sort((a, b) => a.priority.compareTo(b.priority));
    return contacts;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return null;
  }

  static bool? _asBool(Object? value) => value is bool ? value : null;

  static String? _asString(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    return null;
  }
}
