import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/db/storage_keys.dart';
import 'package:risk_drive/data/util/backoff.dart';

DetectionResult _crash({double confidence = 0.95}) => DetectionResult(
      eventClass: EventClass.crash,
      confidence: confidence,
      severity: Severity.severe,
    );

Backoff get _noBackoff =>
    Backoff(base: Duration.zero, cap: Duration.zero, jitterRatio: 0);

/// Flips a byte inside the first Hive frame so its CRC no longer matches.
/// (Copied from phase1_test.dart; truncation alone is silent crash recovery.)
Future<void> _corruptFirstFrame(String path) async {
  final file = File(path);
  final bytes = await file.readAsBytes();
  final index = bytes.length > 12 ? 8 : bytes.length ~/ 2;
  bytes[index] = bytes[index] ^ 0xFF;
  await file.writeAsBytes(bytes, flush: true);
}

/// Reads the snapshot after the caller has awaited `LocalData.flush()`.
Future<Map<String, dynamic>> _readSnapshot(File file) async {
  expect(await file.exists(), isTrue, reason: 'snapshot file was not written');
  return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
}

Accident _accident({
  required String id,
  required AccidentStatus status,
  EventClass eventClass = EventClass.crash,
  required int detectedAt,
  int? countdownStartedAt,
  String? tripId,
}) =>
    Accident(
      id: id,
      tripId: tripId,
      detectedAt: detectedAt,
      eventClass: eventClass,
      confidence: 0.9,
      detectionSource: DetectionSource.aiCnn,
      status: status,
      countdownSec: 10,
      countdownStartedAt: countdownStartedAt,
      updatedAt: detectedAt,
    );

EmergencyAlert _alert({
  required String accidentId,
  required String contactId,
  required AlertStatus status,
  required int at,
  AlertKind kind = AlertKind.initial,
  String? errorCode,
}) =>
    EmergencyAlert(
      id: EmergencyAlert.buildId(
        accidentId: accidentId,
        contactId: contactId,
        channel: AlertChannel.sms,
        kind: kind,
      ),
      accidentId: accidentId,
      contactId: contactId,
      contactNameSnapshot: 'Snapshot',
      phoneSnapshot: '+201200000000',
      channel: AlertChannel.sms,
      kind: kind,
      message: 'message',
      status: status,
      createdAt: at,
      updatedAt: at,
      errorCode: errorCode,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LogRepository', () {
    late Directory tempDir;
    late AppDatabase db;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_logs_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('keeps the newest entries and trims by age', () async {
      var now = 1000000;
      final logs = LogRepository(
        db,
        maxEntries: 3,
        maxAge: const Duration(days: 1),
        clock: () => now,
      );

      for (var index = 0; index < 5; index++) {
        now += 1000;
        await logs.add('tag', 'message $index');
      }

      final recent = await logs.recent();
      expect(recent.map((entry) => entry.message), [
        'message 4',
        'message 3',
        'message 2',
      ]);

      // Age trim: move the clock two days forward and add one more entry.
      now += const Duration(days: 2).inMilliseconds;
      await logs.add('tag', 'fresh');

      final remaining = await logs.all();
      expect(remaining.length, 1);
      expect(remaining.single.message, 'fresh');
    });

    test('is a no-op before the lazy log box is open', () async {
      await db.close();
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_logs_closed_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: false);
      final logs = LogRepository(db);

      expect(await logs.add('tag', 'ignored'), isNull);
      expect(await logs.all(), isEmpty);
      expect(await logs.trim(), 0);
    });
  });

  group('NativeSnapshotWriter', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('resqdrive_snapshot_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('writes the docs/04 §6 payload atomically', () async {
      final writer = NativeSnapshotWriter(tempDir.path, clock: () => 1767000000000);
      final activeSecond = EmergencyContact(
        id: 'contact-2',
        name: 'Second',
        phoneE164: '+201000000000',
        phoneDisplay: '01000000000',
        priority: 2,
        createdAt: 1,
      );
      final activeFirst = EmergencyContact(
        id: 'contact-1',
        name: 'First',
        phoneE164: '+201200000000',
        phoneDisplay: '01200000000',
        priority: 1,
        createdAt: 2,
      );
      final inactive = EmergencyContact(
        id: 'contact-3',
        name: 'Inactive',
        phoneE164: '+201100000000',
        phoneDisplay: '01100000000',
        priority: 3,
        isActive: false,
        createdAt: 3,
      );
      final deleted = EmergencyContact(
        id: 'contact-4',
        name: 'Deleted',
        phoneE164: '+201500000000',
        phoneDisplay: '01500000000',
        priority: 4,
        createdAt: 4,
        deletedAt: 5,
      );

      final payload = await writer.write(
        settings: AppSettings(
          countdownSec: 15,
          alertPolicy: AlertPolicy.immediateOnHighConfidence,
          immediateAlertThreshold: 0.95,
          maxRetries: 6,
          sendCancellationUpdate: false,
          userDisplayName: 'Beshoy',
          languageCode: 'ar',
        ),
        contacts: [activeSecond, inactive, deleted, activeFirst],
      );

      expect(payload['version'], 1);
      expect(payload['writtenAt'], 1767000000000);
      expect(payload['settings']['countdownSec'], 15);
      expect(payload['settings']['alertPolicy'], AlertPolicy.immediateOnHighConfidence.code);
      expect(payload['settings']['sendCancellationUpdate'], isFalse);
      final contacts = payload['contacts'] as List<dynamic>;
      expect(contacts.length, 2);
      expect(contacts.first['id'], 'contact-1');
      expect(contacts.last['id'], 'contact-2');

      final file = File(p.join(tempDir.path, NativeFiles.emergencySnapshot));
      expect(await file.exists(), isTrue);
      expect(await File('${file.path}.tmp').exists(), isFalse);
      final decoded = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      expect((decoded['contacts'] as List<dynamic>).length, 2);

      // Overwrite works on every platform (Windows deletes then renames).
      await writer.write(
        settings: AppSettings(countdownSec: 20),
        contacts: [activeFirst],
      );
      final overwritten = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(overwritten['settings']['countdownSec'], 20);
      expect((overwritten['contacts'] as List<dynamic>).length, 1);
    });
  });

  group('Snapshot writer wiring', () {
    late Directory tempDir;
    late LocalData local;
    late File snapshot;

    setUp(() async {
      await Hive.close();
      tempDir =
          await Directory.systemTemp.createTemp('resqdrive_snapshot_wiring_');
      local = await LocalData.open(directory: tempDir.path);
      snapshot = File(p.join(tempDir.path, NativeFiles.emergencySnapshot));
      // ensureDefaults schedules the first write; flush drains it.
      await local.flush();
    });

    tearDown(() async {
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('rewrites the native snapshot after every contacts/settings write',
        () async {
      final first = (await local.contacts.add('Mona', '01200000000')).value;
      final second = (await local.contacts.add('Ali', '01000000000')).value;

      await local.flush();
      var payload = await _readSnapshot(snapshot);
      expect(
        (payload['contacts'] as List).map((contact) => contact['id']),
        [first.id, second.id],
      );

      final renamed =
          local.contacts.byId(first.id)!.copyWith(name: 'Mona Updated');
      expect((await local.contacts.update(renamed)).isSuccess, isTrue);
      await local.flush();
      payload = await _readSnapshot(snapshot);
      expect(payload['contacts'][0]['name'], 'Mona Updated');

      await local.contacts.reorder([second.id, first.id]);
      await local.flush();
      payload = await _readSnapshot(snapshot);
      expect(
        (payload['contacts'] as List).map((contact) => contact['id']),
        [second.id, first.id],
      );

      await local.settings
          .update((settings) => settings.copyWith(countdownSec: 25));
      await local.flush();
      payload = await _readSnapshot(snapshot);
      expect(payload['settings']['countdownSec'], 25);

      await local.contacts.remove(second.id);
      await local.flush();
      payload = await _readSnapshot(snapshot);
      expect((payload['contacts'] as List).single['id'], first.id);
    });
  });

  group('NativeOutboxIngestor', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late ContactsRepository contacts;
    late AccidentRepository accidents;
    late AlertRepository alerts;
    late LogRepository logs;
    late NativeOutboxIngestor outbox;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_outbox_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      contacts = ContactsRepository(db);
      accidents = AccidentRepository(db);
      alerts = AlertRepository(db, backoff: _noBackoff);
      logs = LogRepository(db);
      outbox = NativeOutboxIngestor(
        db,
        accidents: accidents,
        alerts: alerts,
        contacts: contacts,
        logs: logs,
      );
      await settings.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    File outboxFile() =>
        File(p.join(tempDir.path, NativeFiles.nativeOutbox));

    File processingFile() =>
        File(p.join(tempDir.path, NativeFiles.nativeOutboxProcessing));

    Future<void> appendLines(List<Map<String, dynamic>> lines) async {
      final text = '${lines.map(jsonEncode).join('\n')}\n';
      await outboxFile().writeAsString(text,
          mode: FileMode.append, flush: true);
    }

    Future<EmergencyContact> addContact(String name, String phone) async {
      final result = await contacts.add(name, phone);
      expect(result.isSuccess, isTrue);
      return result.value;
    }

    test('applies accident, countdown, alert sent and alert failed events',
        () async {
      final contact = await addContact('Mona', '01200000000');
      final now = DateTime.now().millisecondsSinceEpoch;

      await appendLines([
        {
          'eventId': 'e1',
          'type': 'accident_detected',
          'at': now,
          'accidentId': 'acc-outbox-1',
          'eventClass': 'crash',
          'confidence': 0.93,
          'lat': 30.0,
          'lng': 31.2,
          'accuracyM': 12.0,
          'speedMps': 22.0,
        },
        {
          'eventId': 'e2',
          'type': 'countdown_started',
          'at': now,
          'accidentId': 'acc-outbox-1',
          'sec': 10,
        },
      ]);

      final first = await outbox.ingest();
      expect(first.eventsApplied, 2);
      expect(first.malformedLines, 0);
      expect(first.filesProcessed, 1);
      expect(await outboxFile().exists(), isFalse);
      expect(await processingFile().exists(), isFalse);

      final accident = accidents.byId('acc-outbox-1')!;
      expect(accident.status, AccidentStatus.countdown);
      expect(accident.detectedAt, now);
      expect(accident.lat, 30.0);
      expect(accident.confidence, 0.93);

      await accidents.markAlertTriggered(
        accident.id,
        TriggerReason.countdownExpired,
      );
      await alerts.createForAccident(accident, [contact], 'Accident');

      await appendLines([
        {
          'eventId': 'e3',
          'type': 'alert_sent',
          'at': now,
          'accidentId': accident.id,
          'contactId': contact.id,
          'kind': 'initial',
        },
      ]);
      final second = await outbox.ingest();
      expect(second.eventsApplied, 1);
      expect(alerts.forAccident(accident.id).single.status,
          AlertStatus.sentToCarrier);

      final secondContact = await addContact('Ali', '01000000000');
      await alerts.createForAccident(
        accidents.byId(accident.id)!,
        [secondContact],
        'Accident',
      );
      await appendLines([
        {
          'eventId': 'e4',
          'type': 'alert_failed',
          'at': now,
          'accidentId': accident.id,
          'contactId': secondContact.id,
          'kind': 'initial',
          'code': 'NO_SERVICE',
        },
      ]);
      final third = await outbox.ingest();
      expect(third.eventsApplied, 1);

      final failed = alerts
          .forAccident(accident.id)
          .firstWhere((alert) => alert.contactId == secondContact.id);
      expect(failed.status, AlertStatus.failed);
      expect(failed.errorCode, 'NO_SERVICE');
    });

    test('records an alert the native path sent before the app had a row',
        () async {
      final contact = await addContact('Mona', '01200000000');
      final now = DateTime.now().millisecondsSinceEpoch;
      const body = 'ResQDrive: possible accident at 30.0,31.2';

      await appendLines([
        {
          'eventId': 'n1',
          'type': 'accident_detected',
          'at': now,
          'accidentId': 'acc-native-send',
          'eventClass': 'crash',
          'confidence': 0.95,
        },
        {
          'eventId': 'n2',
          'type': 'countdown_started',
          'at': now,
          'accidentId': 'acc-native-send',
          'sec': 10,
        },
        {
          'eventId': 'n3',
          'type': 'alert_sent',
          'at': now,
          'accidentId': 'acc-native-send',
          'contactId': contact.id,
          'kind': 'initial',
          'body': body,
        },
      ]);

      final result = await outbox.ingest();
      expect(result.eventsApplied, 3);
      expect(result.malformedLines, 0);

      final rows = alerts.forAccident('acc-native-send');
      expect(rows.length, 1);
      expect(rows.single.contactId, contact.id);
      expect(rows.single.message, body);
      expect(rows.single.status, AlertStatus.sentToCarrier);

      // Out of countdown, so recovery cannot queue a second send for it.
      final accident = accidents.byId('acc-native-send')!;
      expect(accident.status, AccidentStatus.alertTriggered);
      expect(accidents.triggeredWithoutInitialAlerts(),
          isNot(contains('acc-native-send')));

      // A replayed line neither adds a row nor changes the outcome.
      await appendLines([
        {
          'eventId': 'n3',
          'type': 'alert_sent',
          'at': now,
          'accidentId': 'acc-native-send',
          'contactId': contact.id,
          'kind': 'initial',
          'body': body,
        },
      ]);
      expect((await outbox.ingest()).eventsApplied, 1);
      expect(alerts.forAccident('acc-native-send').length, 1);
      expect(alerts.forAccident('acc-native-send').single.status,
          AlertStatus.sentToCarrier);
    });

    test('replaying the same accident event does not duplicate it', () async {
      final line = <String, dynamic>{
        'eventId': 'dup-1',
        'type': 'accident_detected',
        'at': DateTime.now().millisecondsSinceEpoch,
        'accidentId': 'acc-outbox-dup',
        'eventClass': 'crash',
        'confidence': 0.8,
      };

      await appendLines([line]);
      expect((await outbox.ingest()).eventsApplied, 1);
      await appendLines([line]);
      expect((await outbox.ingest()).eventsApplied, 1);

      final matches = accidents
          .all()
          .where((accident) => accident.id == 'acc-outbox-dup')
          .toList();
      expect(matches.length, 1);
    });

    test('skips malformed lines and consumes the whole renamed batch',
        () async {
      final full = jsonEncode(<String, dynamic>{
        'eventId': 'good-1',
        'type': 'accident_detected',
        'at': DateTime.now().millisecondsSinceEpoch,
        'accidentId': 'acc-outbox-good',
        'eventClass': 'crash',
        'confidence': 0.7,
      });
      final partial = jsonEncode(<String, dynamic>{
        'eventId': 'partial-1',
        'type': 'accident_detected',
        'at': DateTime.now().millisecondsSinceEpoch,
        'accidentId': 'acc-outbox-partial',
        'eventClass': 'crash',
        'confidence': 0.7,
      });
      final split = partial.length ~/ 2;

      await outboxFile().writeAsString(
        '$full\n{bad json}\n${partial.substring(0, split)}',
        flush: true,
      );

      final first = await outbox.ingest();
      expect(first.eventsApplied, 1);
      // The bad JSON line and the truncated trailing line are both malformed;
      // the native contract requires one complete line per event.
      expect(first.malformedLines, 2);
      expect(first.filesProcessed, 1);
      expect(accidents.byId('acc-outbox-good'), isNotNull);
      expect(accidents.byId('acc-outbox-partial'), isNull);
      expect(await outboxFile().exists(), isFalse);
      expect(await processingFile().exists(), isFalse);
    });

    test('processes a leftover .processing batch before the live file',
        () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await processingFile().writeAsString(
        '${jsonEncode(<String, dynamic>{
          'eventId': 'leftover-1',
          'type': 'accident_detected',
          'at': now,
          'accidentId': 'acc-outbox-leftover',
          'eventClass': 'manual_sos',
          'confidence': 1.0,
        })}\n',
        flush: true,
      );
      await appendLines([
        {
          'eventId': 'live-1',
          'type': 'accident_detected',
          'at': now,
          'accidentId': 'acc-outbox-live',
          'eventClass': 'crash',
          'confidence': 0.9,
        },
      ]);

      final result = await outbox.ingest();
      expect(result.eventsApplied, 2);
      expect(result.malformedLines, 0);
      expect(result.filesProcessed, 2);
      expect(accidents.byId('acc-outbox-leftover')!.eventClass,
          EventClass.manualSos);
      expect(accidents.byId('acc-outbox-live')!.eventClass, EventClass.crash);
      expect(await processingFile().exists(), isFalse);
      expect(await outboxFile().exists(), isFalse);
    });
  });

  group('RecoveryService', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late ContactsRepository contacts;
    late TripRepository trips;
    late AccidentRepository accidents;
    late AlertRepository alerts;
    late LogRepository logs;
    late RecoveryService recovery;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_recovery_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      contacts = ContactsRepository(db);
      trips = TripRepository(db);
      accidents = AccidentRepository(db);
      alerts = AlertRepository(db, backoff: _noBackoff);
      logs = LogRepository(db);
      recovery = RecoveryService(
        db,
        trips: trips,
        accidents: accidents,
        alerts: alerts,
        logs: logs,
      );
      await settings.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('interrupts active trips and fails over countdown accidents',
        () async {
      final trip = await trips.start(lat: 30, lng: 31);
      await trips.checkpoint(trip.id, lat: 30.1, lng: 31.1);
      final checkpointAt = trips.byId(trip.id)!.lastCheckpointAt;

      final now = DateTime.now().millisecondsSinceEpoch;
      final fresh = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.countdown,
        detectedAt: now - 60000,
        countdownStartedAt: now - 60000,
      );
      final stale = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.countdown,
        detectedAt: now - 11 * 60000,
        countdownStartedAt: now - 11 * 60000,
      );
      await db.accidentsBox.put(fresh.id, fresh);
      await db.accidentsBox.put(stale.id, stale);

      final report = await recovery.run();

      expect(report.interruptedTrips, 1);
      expect(report.triggeredAccidents, 1);
      expect(report.expiredAccidents, 1);
      expect(trips.byId(trip.id)!.status, TripStatus.interrupted);
      expect(trips.byId(trip.id)!.endedAt, checkpointAt);
      expect(db.meta.activeTripId, isNull);
      expect(accidents.byId(fresh.id)!.status, AccidentStatus.alertTriggered);
      expect(accidents.byId(fresh.id)!.triggerReason,
          TriggerReason.recoveryAfterRestart);
      expect(accidents.byId(stale.id)!.status, AccidentStatus.expired);
      expect(report.awaitingInitialAlerts, [fresh.id]);

      final entries = await logs.all();
      expect(
        entries.any((entry) =>
            entry.tag == 'recovery' && entry.message.contains('Recovered')),
        isTrue,
      );
    });

    test('resends a sending alert once, then abandons it on a second crash',
        () async {
      final contactResult = await contacts.add('Mona', '01200000000');
      final contact = contactResult.value;
      final now = DateTime.now().millisecondsSinceEpoch;
      final accident = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.alertTriggered,
        detectedAt: now,
      );
      await db.accidentsBox.put(accident.id, accident);
      final created =
          await alerts.createForAccident(accident, [contact], 'Accident');
      expect(await alerts.claimForSending(created.single.id), isTrue);
      expect(alerts.forAccident(accident.id).single.status, AlertStatus.sending);

      final first = await recovery.run();
      expect(first.recoveredAlerts, 1);
      final recovered = alerts.forAccident(accident.id).single;
      expect(recovered.status, AlertStatus.queued);
      expect(recovered.errorCode, 'RESENT_AFTER_CRASH');

      expect(await alerts.claimForSending(recovered.id), isTrue);
      await recovery.run();
      final abandoned = alerts.forAccident(accident.id).single;
      expect(abandoned.status, AlertStatus.abandoned);
    });

    test('does not hand off an accident that already has initial alerts',
        () async {
      final contact = (await contacts.add('Mona', '01200000000')).value;
      final now = DateTime.now().millisecondsSinceEpoch;
      final accident = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.countdown,
        detectedAt: now,
        countdownStartedAt: now,
      );
      await db.accidentsBox.put(accident.id, accident);
      await alerts.createForAccident(accident, [contact], 'Accident');

      final report = await recovery.run();

      expect(report.triggeredAccidents, 1);
      expect(
        accidents.byId(accident.id)!.status,
        AccidentStatus.alertTriggered,
      );
      expect(report.awaitingInitialAlerts, isEmpty);
    });

    test('triggeredWithoutInitialAlerts ignores non-initial alerts',
        () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final missing = _accident(
        id: 'acc-missing',
        status: AccidentStatus.alertTriggered,
        detectedAt: now - 3,
      );
      final withInitial = _accident(
        id: 'acc-with-initial',
        status: AccidentStatus.alertTriggered,
        detectedAt: now - 2,
      );
      final cancellationOnly = _accident(
        id: 'acc-cancel-only',
        status: AccidentStatus.alertTriggered,
        detectedAt: now - 1,
      );
      final detected = _accident(
        id: 'acc-detected',
        status: AccidentStatus.detected,
        detectedAt: now,
      );
      final deleted = _accident(
        id: 'acc-deleted',
        status: AccidentStatus.alertTriggered,
        detectedAt: now,
      ).copyWith(deletedAt: now);
      await db.accidentsBox.putAll({
        missing.id: missing,
        withInitial.id: withInitial,
        cancellationOnly.id: cancellationOnly,
        detected.id: detected,
        deleted.id: deleted,
      });

      final initial = _alert(
        accidentId: withInitial.id,
        contactId: 'c1',
        status: AlertStatus.queued,
        at: now,
      );
      final cancellation = _alert(
        accidentId: cancellationOnly.id,
        contactId: 'c2',
        status: AlertStatus.queued,
        at: now,
        kind: AlertKind.cancellation,
      );
      await db.alertsBox.putAll({
        initial.id: initial,
        cancellation.id: cancellation,
      });

      expect(
        accidents.triggeredWithoutInitialAlerts(),
        ['acc-missing', 'acc-cancel-only'],
      );
    });
  });

  group('CleanupService', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late LogRepository logs;
    late CleanupService cleanup;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_cleanup_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      logs = LogRepository(db, maxEntries: 5);
      cleanup = CleanupService(
        db,
        logs: logs,
        nearMissMax: 2,
        debugWindowMax: 20,
      );
      await settings.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('deletes eligible accidents and cascades terminal alerts only',
        () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final day = const Duration(days: 1).inMilliseconds;

      final near1 = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.loggedOnly,
        eventClass: EventClass.nearMiss,
        detectedAt: now - 10 * day,
      );
      final near2 = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.loggedOnly,
        eventClass: EventClass.nearMiss,
        detectedAt: now - 11 * day,
      );
      final near3 = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.loggedOnly,
        eventClass: EventClass.nearMiss,
        detectedAt: now - 12 * day,
      );
      final oldNear = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.loggedOnly,
        eventClass: EventClass.nearMiss,
        detectedAt: now - 91 * day,
      );
      await db.accidentsBox.putAll({
        near1.id: near1,
        near2.id: near2,
        near3.id: near3,
        oldNear.id: oldNear,
      });

      final cancelledWithDelivered = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.cancelled,
        detectedAt: now - 366 * day,
      );
      final cancelledWithPending = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.cancelled,
        detectedAt: now - 366 * day,
      );
      await db.accidentsBox.putAll({
        cancelledWithDelivered.id: cancelledWithDelivered,
        cancelledWithPending.id: cancelledWithPending,
      });

      final delivered = _alert(
        accidentId: cancelledWithDelivered.id,
        contactId: 'c1',
        status: AlertStatus.delivered,
        at: now - 366 * day,
      );
      final pending = _alert(
        accidentId: cancelledWithPending.id,
        contactId: 'c2',
        status: AlertStatus.queued,
        at: now - 366 * day,
      );
      await db.alertsBox.putAll({
        delivered.id: delivered,
        pending.id: pending,
      });

      final report = await cleanup.run();

      expect(report.skipped, isFalse);
      expect(db.accidentsBox.get(near3.id), isNull);
      expect(db.accidentsBox.get(near1.id), isNotNull);
      expect(db.accidentsBox.get(near2.id), isNotNull);
      expect(db.accidentsBox.get(oldNear.id), isNull);
      expect(db.accidentsBox.get(cancelledWithDelivered.id), isNull);
      expect(db.alertsBox.get(delivered.id), isNull);
      expect(db.accidentsBox.get(cancelledWithPending.id), isNotNull);
      expect(db.alertsBox.get(pending.id), isNotNull);
      expect(db.meta.lastCleanupAt, greaterThan(0));
    });

    test('keeps trips with accidents, active trips and pending emergencies',
        () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final day = const Duration(days: 1).inMilliseconds;

      final orphan = Trip(
        id: db.ids.v7(),
        startedAt: now - 200 * day,
        endedAt: now - 200 * day,
        status: TripStatus.completed,
      );
      final pinned = Trip(
        id: db.ids.v7(),
        startedAt: now - 200 * day,
        endedAt: now - 200 * day,
        status: TripStatus.completed,
      );
      final active = Trip(
        id: db.ids.v7(),
        startedAt: now - 200 * day,
        status: TripStatus.active,
      );
      await db.tripsBox.putAll({
        orphan.id: orphan,
        pinned.id: pinned,
        active.id: active,
      });
      await db.accidentsBox.put(
        'pinned-accident',
        _accident(
          id: 'pinned-accident',
          status: AccidentStatus.resolved,
          detectedAt: now,
          tripId: pinned.id,
        ),
      );

      await cleanup.run();

      expect(db.tripsBox.get(orphan.id), isNull);
      expect(db.tripsBox.get(pinned.id), isNotNull);
      expect(db.tripsBox.get(active.id), isNotNull);

      final liveAccident = _accident(
        id: db.ids.v7(),
        status: AccidentStatus.detected,
        detectedAt: now,
      );
      await db.accidentsBox.put(liveAccident.id, liveAccident);
      await db.alertsBox.put(
        'live-alert',
        _alert(
          accidentId: liveAccident.id,
          contactId: 'c3',
          status: AlertStatus.queued,
          at: now,
        ),
      );

      final skipped = await cleanup.run();
      expect(skipped.skipped, isTrue);
      expect(db.accidentsBox.get(liveAccident.id), isNotNull);
      expect(db.alertsBox.get('live-alert'), isNotNull);
    });

    test('trims debug windows to the newest 20 / 7 days', () async {
      await db.openDebugWindowsBox();
      final now = DateTime.now().millisecondsSinceEpoch;
      final hour = const Duration(hours: 1).inMilliseconds;

      for (var index = 0; index < 25; index++) {
        final window = DebugWindow(
          accidentId: 'accident-$index',
          capturedAt: now - index * hour,
          sampleRateHz: 50,
          channels: const ['ax'],
          data: Uint8List.fromList([index]),
        );
        await db.debugWindowsBox!.put('window-$index', window);
      }
      final old = DebugWindow(
        accidentId: 'old',
        capturedAt: now - const Duration(days: 8).inMilliseconds,
        sampleRateHz: 50,
        channels: const ['ax'],
        data: Uint8List.fromList([0]),
      );
      await db.debugWindowsBox!.put('window-old', old);

      final report = await cleanup.run();

      expect(report.debugWindowsDeleted, 6);
      expect(db.debugWindowsBox!.length, 20);
      expect(await db.debugWindowsBox!.get('window-old'), isNull);
      expect(await db.debugWindowsBox!.get('window-0'), isNotNull);
    });
  });

  group('MigrationRunner', () {
    late Directory tempDir;
    late AppDatabase db;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_migration_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('migrates v1 to v2 and removes the backup on success', () async {
      await db.meta.setSchemaVersion(1);
      final runner = MigrationRunner(
        db,
        targetVersion: 2,
        steps: {
          1: (database) async {
            await database.meta.setLastCleanupAt(42);
          },
        },
      );

      final result = await runner.run();

      expect(result.failed, isFalse);
      expect(result.migrated, isTrue);
      expect(db.meta.schemaVersion, 2);
      expect(db.meta.lastCleanupAt, 42);
      expect(result.backupPath, isNotNull);
      expect(await Directory(result.backupPath!).exists(), isFalse);
    });

    test('keeps the backup and the old version when a step fails', () async {
      await db.meta.setSchemaVersion(1);
      final runner = MigrationRunner(
        db,
        targetVersion: 2,
        steps: {
          1: (database) async {
            throw StateError('migration failed');
          },
        },
      );

      final result = await runner.run();

      expect(result.failed, isTrue);
      expect(result.backupKept, isTrue);
      expect(db.meta.schemaVersion, 1);
      expect(result.backupPath, isNotNull);
      final backup = Directory(result.backupPath!);
      expect(await backup.exists(), isTrue);
      final files = await backup
          .list()
          .where((entity) => entity is File && entity.path.endsWith('.hive'))
          .toList();
      expect(files, isNotEmpty);
    });

    test('refuses a downgrade and baselines a fresh install', () async {
      await db.meta.setSchemaVersion(3);
      final downgrade = await MigrationRunner(db, targetVersion: 2).run();
      expect(downgrade.failed, isTrue);
      expect(db.meta.schemaVersion, 3);

      await db.meta.setSchemaVersion(0);
      final fresh = await MigrationRunner(db, targetVersion: 1).run();
      expect(fresh.failed, isFalse);
      expect(fresh.toVersion, 1);
      expect(fresh.backupPath, isNull);
      expect(db.meta.schemaVersion, 1);
    });
  });

  group('SnapshotReconciler', () {
    late Directory tempDir;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_reconcile_');
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('restores missing settings and contacts at startup', () async {
      final snapshot = <String, dynamic>{
        'version': 1,
        'writtenAt': DateTime.now().millisecondsSinceEpoch,
        'settings': <String, dynamic>{
          'countdownSec': 20,
          'alertPolicy': AlertPolicy.immediateOnHighConfidence.code,
          'immediateAlertThreshold': 0.95,
          'maxRetries': 6,
          'sendCancellationUpdate': false,
          'userDisplayName': 'Restored',
          'languageCode': 'ar',
        },
        'contacts': <Map<String, dynamic>>[
          {
            'id': 'contact-2',
            'name': 'Second',
            'phoneE164': '+201000000000',
            'priority': 2,
          },
          {
            'id': 'contact-1',
            'name': 'First',
            'phoneE164': '+201200000000',
            'priority': 1,
          },
        ],
      };
      await File(p.join(tempDir.path, NativeFiles.emergencySnapshot))
          .writeAsString(jsonEncode(snapshot), flush: true);

      final db = await AppDatabase.init(
        directory: tempDir.path,
        openDeferred: false,
      );

      expect(db.snapshotReconcile.changed, isTrue);
      expect(db.snapshotReconcile.settingsRestored, isTrue);
      expect(db.snapshotReconcile.contactsRestored, 2);
      expect(db.settingsBox.get(SettingsKeys.singleton)!.countdownSec, 20);
      final restored = db.contactsBox.values.toList()
        ..sort((a, b) => a.priority.compareTo(b.priority));
      expect(restored.map((contact) => contact.id), ['contact-1', 'contact-2']);
      expect(restored.map((contact) => contact.priority), [1, 2]);

      await db.close();
    });

    test('keeps an existing settings record and does not duplicate contacts',
        () async {
      var db = await AppDatabase.init(
        directory: tempDir.path,
        openDeferred: false,
      );
      await db.settingsBox.put(
        SettingsKeys.singleton,
        AppSettings(countdownSec: 25),
      );
      await db.contactsBox.put(
        'contact-1',
        EmergencyContact(
          id: 'contact-1',
          name: 'Edited',
          phoneE164: '+201200000000',
          phoneDisplay: '01200000000',
          priority: 1,
        ),
      );
      await db.close();
      await Hive.close();

      final snapshot = <String, dynamic>{
        'version': 1,
        'writtenAt': DateTime.now().millisecondsSinceEpoch,
        'settings': <String, dynamic>{'countdownSec': 10},
        'contacts': <Map<String, dynamic>>[
          {
            'id': 'contact-1',
            'name': 'Original',
            'phoneE164': '+201200000000',
            'priority': 1,
          },
          {
            'id': 'contact-2',
            'name': 'Second',
            'phoneE164': '+201000000000',
            'priority': 2,
          },
        ],
      };
      await File(p.join(tempDir.path, NativeFiles.emergencySnapshot))
          .writeAsString(jsonEncode(snapshot), flush: true);

      db = await AppDatabase.init(directory: tempDir.path, openDeferred: false);
      expect(db.settingsBox.get(SettingsKeys.singleton)!.countdownSec, 25);
      expect(db.snapshotReconcile.settingsRestored, isFalse);
      expect(db.contactsBox.get('contact-1')!.name, 'Edited');
      expect(db.contactsBox.get('contact-2'), isNotNull);
      expect(db.contactsBox.length, 2);
      await db.close();
    });

    test('never restores a contact id that has a local tombstone', () async {
      var db = await AppDatabase.init(
        directory: tempDir.path,
        openDeferred: false,
      );
      await db.contactsBox.put(
        'contact-deleted',
        EmergencyContact(
          id: 'contact-deleted',
          name: 'Deleted',
          phoneE164: '+201500000000',
          phoneDisplay: '01500000000',
          priority: 1,
          deletedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await db.close();
      await Hive.close();

      final snapshot = <String, dynamic>{
        'version': 1,
        'writtenAt': DateTime.now().millisecondsSinceEpoch,
        'settings': <String, dynamic>{'countdownSec': 10},
        'contacts': <Map<String, dynamic>>[
          {
            'id': 'contact-deleted',
            'name': 'Deleted',
            'phoneE164': '+201500000000',
            'priority': 1,
          },
          {
            'id': 'contact-new',
            'name': 'New',
            'phoneE164': '+201000000000',
            'priority': 2,
          },
        ],
      };
      await File(p.join(tempDir.path, NativeFiles.emergencySnapshot))
          .writeAsString(jsonEncode(snapshot), flush: true);

      db = await AppDatabase.init(
        directory: tempDir.path,
        openDeferred: false,
      );

      expect(db.contactsBox.get('contact-deleted')!.isDeleted, isTrue);
      expect(db.contactsBox.get('contact-new'), isNotNull);
      expect(db.snapshotReconcile.contactsRestored, 1);
      expect(
        db.contactsBox.values
            .where((contact) => !contact.isDeleted)
            .map((contact) => contact.id),
        ['contact-new'],
      );
      await db.close();
    });
  });

  group('Startup logging', () {
    late Directory tempDir;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_startuplog_');
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('R5: a quarantined box is recorded in the diagnostic log', () async {
      final db = await AppDatabase.init(
        directory: tempDir.path,
        openDeferred: true,
      );
      await SettingsRepository(db).ensureDefaults();
      await db.close();
      await Hive.close();

      await _corruptFirstFrame(p.join(tempDir.path, 'settingsbox.hive'));

      final local = await LocalData.open(directory: tempDir.path);
      expect(local.hadRecovery, isTrue);
      final entries = await local.logs.all();
      expect(
        entries.any((entry) =>
            entry.tag == 'recovery' &&
            entry.message.contains('settingsBox')),
        isTrue,
        reason: 'the corruption report must reach the log ring buffer',
      );
      await local.close();
    });
  });

  group('Phase 3 recovery regressions', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late ContactsRepository contacts;
    late AccidentRepository accidents;
    late AlertRepository alerts;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_regression_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      contacts = ContactsRepository(db);
      accidents = AccidentRepository(db);
      alerts = AlertRepository(db, backoff: _noBackoff);
      await settings.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('U14: UUIDv7 box keys iterate in chronological order', () async {
      final ids = <String>[];
      for (var index = 0; index < 50; index++) {
        final id = db.ids.v7();
        ids.add(id);
        await db.tripsBox.put(
          id,
          Trip(id: id, startedAt: index, status: TripStatus.completed),
        );
      }

      final keys = db.tripsBox.keys.cast<String>().toList();
      expect(keys, ids);
    });

    test('R1/R2: a crash between create and markSent resumes without duplicates',
        () async {
      final contactResult = await contacts.add('Mona', '01200000000');
      final contact = contactResult.value;
      final accident = await accidents.recordDetected(_crash());
      await accidents.markAlertTriggered(
        accident.id,
        TriggerReason.countdownExpired,
      );
      final created = await alerts.createForAccident(
        accident,
        [contact],
        'Accident #${accident.referenceCode}',
      );
      expect(created.length, 1);
      expect(await alerts.claimForSending(created.single.id), isTrue);

      await db.close(clean: false);
      await Hive.close();

      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      final reopenedAccidents = AccidentRepository(db);
      final reopenedAlerts = AlertRepository(db, backoff: _noBackoff);
      final reopenedRecovery = RecoveryService(
        db,
        trips: TripRepository(db),
        accidents: reopenedAccidents,
        alerts: reopenedAlerts,
        logs: LogRepository(db),
      );

      await reopenedRecovery.run();

      final recovered = reopenedAlerts.forAccident(accident.id).single;
      expect(recovered.status, AlertStatus.queued);
      expect(recovered.errorCode, 'RESENT_AFTER_CRASH');

      final duplicates = await reopenedAlerts.createForAccident(
        reopenedAccidents.byId(accident.id)!,
        ContactsRepository(db).activeOrdered(),
        'Accident #${accident.referenceCode}',
      );
      expect(duplicates, isEmpty);
      expect(reopenedAlerts.forAccident(accident.id).length, 1);
    });
  });
}
