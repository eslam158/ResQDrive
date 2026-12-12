import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../db/storage_keys.dart';
import '../enums/enums.dart';
import '../models/emergency_alert.dart';
import '../models/emergency_contact.dart';
import '../repositories/accident_repository.dart';
import '../repositories/alert_repository.dart';
import '../repositories/contacts_repository.dart';
import '../util/time.dart';
import 'log_repository.dart';

/// What one outbox ingest pass did.
class OutboxIngestResult {
  const OutboxIngestResult({
    this.eventsApplied = 0,
    this.malformedLines = 0,
    this.filesProcessed = 0,
  });

  final int eventsApplied;
  final int malformedLines;
  final int filesProcessed;

  bool get handledAnything => eventsApplied > 0 || malformedLines > 0;

  OutboxIngestResult merge(OutboxIngestResult other) => OutboxIngestResult(
        eventsApplied: eventsApplied + other.eventsApplied,
        malformedLines: malformedLines + other.malformedLines,
        filesProcessed: filesProcessed + other.filesProcessed,
      );

  @override
  String toString() => 'OutboxIngestResult(eventsApplied: $eventsApplied, '
      'malformedLines: $malformedLines, filesProcessed: $filesProcessed)';
}

/// Ingests `native_outbox.jsonl`, the append-only log written by the native
/// emergency service (docs/04 §7).
///
/// The hand-off is an atomic rename, not a byte cursor:
/// 1. if `native_outbox.processing` exists from a previous crash, process it
///    first;
/// 2. rename `native_outbox.jsonl` → `native_outbox.processing` (atomic);
/// 3. read and apply every line through the repositories;
/// 4. delete the processing file.
///
/// Kotlin must append exactly one complete line per event and close the file
/// each time, so a renamed file is always a consistent batch. Replays are
/// harmless because accident ids and alert keys are deterministic and every
/// repository transition is a compare-and-set.
class NativeOutboxIngestor {
  NativeOutboxIngestor(
    AppDatabase db, {
    required AccidentRepository accidents,
    required AlertRepository alerts,
    required ContactsRepository contacts,
    required LogRepository logs,
    String? directory,
    int Function()? clock,
  })  : _accidents = accidents,
        _alerts = alerts,
        _contacts = contacts,
        _logs = logs,
        directory = directory ?? db.directory,
        _clock = clock ?? nowMs,
        _queue = SerialQueue();

  static const String _tag = 'native_outbox';

  final AccidentRepository _accidents;
  final AlertRepository _alerts;
  final ContactsRepository _contacts;
  final LogRepository _logs;
  final String directory;
  final int Function() _clock;
  final SerialQueue _queue;

  Future<OutboxIngestResult> ingest() {
    return _queue.run(() async {
      var total = const OutboxIngestResult();
      final processing = File(
        p.join(directory, NativeFiles.nativeOutboxProcessing),
      );

      // A previous pass crashed after the rename but before/while applying.
      if (await processing.exists()) {
        total = total.merge(await _process(processing));
      }

      final source = File(p.join(directory, NativeFiles.nativeOutbox));
      if (!await source.exists()) return total;

      // If the processing file could not be deleted, try once more before the
      // rename so the target is free.
      if (await processing.exists()) {
        total = total.merge(await _process(processing));
      }

      try {
        await source.rename(processing.path);
      } on FileSystemException catch (error) {
        await _logs.add(
          _tag,
          'Could not rename native outbox for ingest: $error',
          level: LogLevel.error,
        );
        return total;
      }

      total = total.merge(await _process(processing));
      return total;
    });
  }

  Future<OutboxIngestResult> _process(File file) async {
    String raw;
    try {
      raw = await file.readAsString();
    } catch (error) {
      await _logs.add(
        _tag,
        'Could not read native outbox batch: $error',
        level: LogLevel.error,
      );
      return const OutboxIngestResult();
    }

    var applied = 0;
    var malformed = 0;
    final lines = raw.split('\n');
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index].trim();
      if (line.isEmpty) continue;

      Map<String, dynamic>? event;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map) event = Map<String, dynamic>.from(decoded);
      } catch (_) {
        event = null;
      }
      if (event == null) {
        malformed++;
        await _logs.add(
          _tag,
          'Skipped malformed outbox line ${index + 1}',
          level: LogLevel.warning,
        );
        continue;
      }

      try {
        await _apply(event);
        applied++;
      } catch (error) {
        malformed++;
        await _logs.add(
          _tag,
          'Skipped outbox event "${event['type']}": $error',
          level: LogLevel.error,
        );
      }
    }

    try {
      await file.delete();
    } catch (error) {
      // Keep the file for the next pass; deterministic effects make a retry
      // safe. Do not lose the result of the events already applied.
      await _logs.add(
        _tag,
        'Could not delete processed outbox batch: $error',
        level: LogLevel.error,
      );
    }

    return OutboxIngestResult(
      eventsApplied: applied,
      malformedLines: malformed,
      filesProcessed: 1,
    );
  }

  Future<void> _apply(Map<String, dynamic> event) async {
    final type = _asString(event['type']);
    switch (type) {
      case 'accident_detected':
        await _applyAccidentDetected(event);
      case 'countdown_started':
        await _applyCountdownStarted(event);
      case 'countdown_cancelled':
        await _applyCountdownCancelled(event);
      case 'alert_sent':
        await _applyAlertSent(event);
      case 'alert_failed':
        await _applyAlertFailed(event);
      case 'alert_delivered':
        await _applyAlertDelivered(event);
      default:
        throw FormatException('unknown type "$type"');
    }
  }

  Future<void> _applyAccidentDetected(Map<String, dynamic> event) async {
    final accidentId = _requireString(event, 'accidentId');
    final eventClass = _eventClass(event['eventClass']);
    if (eventClass == null) {
      throw const FormatException('unknown eventClass');
    }

    await _accidents.recordFromNative(
      id: accidentId,
      detectedAt: _asInt(event['at']) ?? _clock(),
      eventClass: eventClass,
      confidence: _asDouble(event['confidence']) ?? 0,
      tripId: _asString(event['tripId']),
      lat: _asDouble(event['lat']),
      lng: _asDouble(event['lng']),
      accuracyM: _asDouble(event['accuracyM']),
      speedMps: _asDouble(event['speedMps']),
    );
  }

  Future<void> _applyCountdownStarted(Map<String, dynamic> event) async {
    final accidentId = _requireString(event, 'accidentId');
    final seconds = _asInt(event['sec']) ?? 10;
    await _accidents.markCountdownStarted(accidentId, seconds);
  }

  Future<void> _applyCountdownCancelled(Map<String, dynamic> event) async {
    final accidentId = _requireString(event, 'accidentId');
    await _accidents.cancel(accidentId);
  }

  Future<void> _applyAlertSent(Map<String, dynamic> event) async {
    final id = _alertId(event);
    await _recordNativeAlert(event, id);
    await _alerts.markSent(id);
  }

  Future<void> _applyAlertFailed(Map<String, dynamic> event) async {
    final id = _alertId(event);
    await _recordNativeAlert(event, id);
    await _alerts.applyNativeFailure(
      id,
      code: _asString(event['code']) ?? 'NATIVE_FAILURE',
      message: _asString(event['message']),
    );
  }

  /// Records the alert row for a result the native path reported.
  ///
  /// The native path sends without Hive, so no row exists yet when its
  /// `alert_sent`/`alert_failed` line arrives. Without this the app would show
  /// the accident as never alerted, and recovery would later create a queued
  /// alert for the same contact, offering a second send for a message that is
  /// already on its way.
  ///
  /// Deliberately narrow: a row is created only for a real native send result,
  /// only for the accident and contact named in that line, with the exact text
  /// the phone sent, and never over an existing (or tombstoned) key.
  Future<void> _recordNativeAlert(
    Map<String, dynamic> event,
    String alertId,
  ) async {
    final accidentId = _requireString(event, 'accidentId');
    if (_alerts.forAccident(accidentId).any((a) => a.id == alertId)) return;

    final accident = _accidents.byId(accidentId);
    if (accident == null) {
      throw FormatException('alert for unknown accident "$accidentId"');
    }
    final contactId = _requireString(event, 'contactId');
    final contact = _contacts.byId(contactId);
    if (contact == null) {
      throw FormatException('alert for unknown contact "$contactId"');
    }

    final created = await _alerts.createForAccident(
      accident,
      <EmergencyContact>[contact],
      _asString(event['body']) ?? '',
    );
    if (created.isEmpty) {
      throw FormatException('alert "$alertId" could not be recorded');
    }

    // The countdown is over on the phone: the accident is no longer counting
    // down, whether the hand-over was accepted or rejected.
    await _accidents.markAlertTriggered(
      accidentId,
      TriggerReason.countdownExpired,
    );
  }

  Future<void> _applyAlertDelivered(Map<String, dynamic> event) async {
    await _alerts.markDelivered(_alertId(event));
  }

  String _alertId(Map<String, dynamic> event) {
    final accidentId = _requireString(event, 'accidentId');
    final contactId = _requireString(event, 'contactId');
    return EmergencyAlert.buildId(
      accidentId: accidentId,
      contactId: contactId,
      channel: AlertChannel.sms,
      kind: _alertKind(event['kind']),
    );
  }

  static String _requireString(Map<String, dynamic> event, String key) {
    final value = _asString(event[key]);
    if (value == null) throw FormatException('missing "$key"');
    return value;
  }

  static EventClass? _eventClass(Object? value) {
    if (value is int) {
      final parsed = EventClass.fromCode(value);
      return parsed == EventClass.unknown ? null : parsed;
    }
    if (value is String) {
      final normalized = value.toLowerCase().replaceAll('-', '_');
      for (final candidate in EventClass.values) {
        if (candidate == EventClass.unknown) continue;
        if (candidate.name.toLowerCase() == normalized ||
            _snake(candidate.name) == normalized) {
          return candidate;
        }
      }
    }
    return null;
  }

  static String _snake(String name) => name.replaceAllMapped(
        RegExp('[A-Z]'),
        (match) => '_${match.group(0)!.toLowerCase()}',
      );

  static AlertKind _alertKind(Object? value) {
    if (value is int) return AlertKind.fromCode(value);
    if (value is String) {
      final normalized = value.toLowerCase();
      for (final kind in AlertKind.values) {
        if (kind.name == normalized) return kind;
      }
    }
    return AlertKind.initial;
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

  static String? _asString(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    return null;
  }
}
