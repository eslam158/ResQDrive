import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/db/box_names.dart';
import 'package:risk_drive/data/db/meta_store.dart';
import 'package:risk_drive/data/db/serial_queue.dart';
import 'package:risk_drive/data/db/storage_keys.dart';
import 'package:risk_drive/data/enums/enums.dart';
import 'package:risk_drive/data/models/models.dart';
import 'package:risk_drive/data/util/backoff.dart';
import 'package:risk_drive/data/util/ids.dart';
import 'package:risk_drive/data/util/phone_normalizer.dart';

/// Flips a byte inside the first Hive frame so its CRC no longer matches.
///
/// Hive silently recovers incomplete *trailing* frames (that is normal crash
/// recovery), so truncation is not a corruption test. A bad checksum on a
/// complete frame makes `openBox` throw, which is the path `AppDatabase` must
/// quarantine.
Future<void> _corruptFirstFrame(String path) async {
  final file = File(path);
  final bytes = await file.readAsBytes();
  final index = bytes.length > 12 ? 8 : bytes.length ~/ 2;
  bytes[index] = bytes[index] ^ 0xFF;
  await file.writeAsBytes(bytes, flush: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('enum codes (docs/03)', () {
    test('every code matches the documented stable int', () {
      expect(TripStatus.unknown.code, 0);
      expect(TripStatus.active.code, 1);
      expect(TripStatus.completed.code, 2);
      expect(TripStatus.interrupted.code, 3);

      expect(EventClass.nearMiss.code, 1);
      expect(EventClass.crash.code, 2);
      expect(EventClass.manualSos.code, 3);

      expect(Severity.severe.code, 3);
      expect(DetectionSource.testButton.code, 4);
      expect(LocationSource.lastKnown.code, 2);

      expect(AccidentStatus.loggedOnly.code, 1);
      expect(AccidentStatus.countdown.code, 3);
      expect(AccidentStatus.alertTriggered.code, 5);
      expect(AccidentStatus.expired.code, 7);

      expect(TriggerReason.countdownExpired.code, 1);
      expect(TriggerReason.recoveryAfterRestart.code, 4);
      expect(AlertSummary.failed.code, 4);

      expect(AlertChannel.sms.code, 1);
      expect(AlertKind.initial.code, 1);
      expect(AlertKind.cancellation.code, 2);
      expect(AlertKind.update.code, 3);

      expect(AlertStatus.queued.code, 1);
      expect(AlertStatus.sending.code, 2);
      expect(AlertStatus.abandoned.code, 7);
      expect(AlertPolicy.countdownAlways.code, 1);
      expect(LogLevel.error.code, 3);
    });

    test('fromCode falls back safely', () {
      expect(TripStatus.fromCode(999), TripStatus.unknown);
      expect(AlertKind.fromCode(999), AlertKind.initial);
      expect(AlertPolicy.fromCode(null), AlertPolicy.countdownAlways);
    });
  });

  group('PhoneNormalizer', () {
    test('normalizes Egyptian local and international formats', () {
      expect(PhoneNormalizer.normalize('01200000000'), '+201200000000');
      expect(PhoneNormalizer.normalize('+20 120 000 0000'), '+201200000000');
      expect(PhoneNormalizer.normalize('0020 120 000 0000'), '+201200000000');
      expect(PhoneNormalizer.normalize('0120-000-0000'), '+201200000000');
      expect(PhoneNormalizer.normalize('+201200000000'), '+201200000000');
      expect(PhoneNormalizer.normalize('010 1234 5678'), '+201012345678');
      expect(PhoneNormalizer.normalize('01123456789'), '+201123456789');
      expect(PhoneNormalizer.normalize('01523456789'), '+201523456789');
      expect(PhoneNormalizer.normalize('١٢٠٠٠٠٠٠٠٠'), '+201200000000');
    });

    test('accepts supported international numbers and rejects invalid numbers', () {
      expect(PhoneNormalizer.normalize(''), isNull);
      expect(PhoneNormalizer.normalize('123'), isNull);
      expect(PhoneNormalizer.normalize('01300000000'), isNull);
      expect(PhoneNormalizer.normalize('0120000000'), isNull);
      expect(PhoneNormalizer.normalize('+1 555 0100'), '+15550100');
      expect(PhoneNormalizer.normalize('+44 7700 900123'), '+447700900123');
      expect(PhoneNormalizer.isValid('01200000000'), isTrue);
      expect(PhoneNormalizer.isValid('+447700900123'), isTrue);
      expect(
        () => PhoneNormalizer.normalizeOrThrow('bad'),
        throwsA(isA<PhoneFormatException>()),
      );
    });
  });

  group('IdGenerator', () {
    test('v4 is a random UUIDv4', () {
      final ids = IdGenerator();
      final value = ids.v4();
      expect(value[14], '4');
      expect(value, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4')));
    });

    test('v7 is time ordered, unique and version 7', () {
      final ids = IdGenerator(random: Random(7));
      final values = [for (var i = 0; i < 2000; i++) ids.v7()];
      expect(values.toSet().length, values.length);
      for (final value in values) {
        expect(value[14], '7');
      }
      final sorted = List<String>.from(values)..sort();
      expect(sorted, values);
    });

    test('alert key is deterministic and reference code is short', () {
      final first = IdGenerator.alertId(
        accidentId: 'a1',
        contactId: 'c1',
        channel: AlertChannel.sms,
        kind: AlertKind.initial,
      );
      final second = IdGenerator.alertId(
        accidentId: 'a1',
        contactId: 'c1',
        channel: AlertChannel.sms,
        kind: AlertKind.initial,
      );
      expect(first, second);
      expect(first, 'a1:c1:1:1');
      expect(IdGenerator.referenceCode('019f13f5-53cb-7abc-...'), '019F');
    });
  });

  group('SerialQueue', () {
    test('never runs two tasks at once and keeps order', () async {
      final queue = SerialQueue();
      var running = 0;
      var maxRunning = 0;
      final order = <int>[];

      await Future.wait([
        for (var i = 0; i < 20; i++)
          queue.run(() async {
            running++;
            maxRunning = max(maxRunning, running);
            order.add(i);
            await Future<void>.delayed(const Duration(milliseconds: 2));
            running--;
          }),
      ]);

      expect(maxRunning, 1);
      expect(order, List<int>.generate(20, (i) => i));
    });

    test('a failing task does not break the chain', () async {
      final queue = SerialQueue();
      final first = queue.run<void>(() => throw StateError('boom'));
      final second = queue.run(() async => 42);

      await expectLater(first, throwsStateError);
      expect(await second, 42);
    });
  });

  group('Backoff', () {
    test('alerts double, cap at 5 minutes and add bounded jitter', () {
      final backoff = Backoff(random: Random(1));
      for (var attempt = 1; attempt <= 8; attempt++) {
        final delay = backoff.delayForAttempt(attempt);
        final exponential = 10000 * pow(2, attempt - 1).toInt();
        final expectedBase = min(exponential, 300000);
        expect(delay.inMilliseconds, greaterThanOrEqualTo(expectedBase));
        expect(delay.inMilliseconds, lessThanOrEqualTo(300000));
      }
      expect(backoff.delayForAttempt(20).inMilliseconds, lessThanOrEqualTo(300000));
    });

    test('sync policy starts at 30 s and caps at 15 min', () {
      final backoff = Backoff.sync;
      expect(backoff.delayForAttempt(1).inMilliseconds,
          inInclusiveRange(30000, 36000));
      expect(backoff.delayForAttempt(20).inMilliseconds,
          lessThanOrEqualTo(900000));
    });

    test('exhausts after max attempts or 60 minutes', () {
      final backoff = Backoff.alerts;
      const created = 1000000;
      expect(
        backoff.isExhausted(7, createdAtMs: created, nowMs: created + 1000),
        isFalse,
      );
      expect(
        backoff.isExhausted(8, createdAtMs: created, nowMs: created + 1000),
        isTrue,
      );
      expect(
        backoff.isExhausted(
          1,
          createdAtMs: created,
          nowMs: created + const Duration(minutes: 61).inMilliseconds,
        ),
        isTrue,
      );
    });
  });

  group('models and adapters', () {
    late Directory tempDir;
    late AppDatabase db;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_models_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('AppSettings round-trips every field', () async {
      final settings = AppSettings(
        countdownSec: 15,
        soundEnabled: false,
        vibrationEnabled: false,
        automaticMonitoring: true,
        alertPolicy: AlertPolicy.immediateOnHighConfidence,
        detectionThreshold: 0.8,
        immediateAlertThreshold: 0.95,
        gpsFreshFixTimeoutSec: 3,
        maxRetries: 5,
        sendCancellationUpdate: false,
        userDisplayName: 'Beshoy',
        isDarkMode: false,
        languageCode: 'en',
        debugLogging: true,
        onboardingCompleted: true,
        updatedAt: 123456,
      );
      await db.settingsBox.put(SettingsKeys.singleton, settings);

      final read = db.settingsBox.get(SettingsKeys.singleton)!;
      expect(read.countdownSec, 15);
      expect(read.soundEnabled, isFalse);
      expect(read.vibrationEnabled, isFalse);
      expect(read.automaticMonitoring, isTrue);
      expect(read.alertPolicy, AlertPolicy.immediateOnHighConfidence);
      expect(read.detectionThreshold, 0.8);
      expect(read.immediateAlertThreshold, 0.95);
      expect(read.gpsFreshFixTimeoutSec, 3);
      expect(read.maxRetries, 5);
      expect(read.sendCancellationUpdate, isFalse);
      expect(read.userDisplayName, 'Beshoy');
      expect(read.isDarkMode, isFalse);
      expect(read.languageCode, 'en');
      expect(read.debugLogging, isTrue);
      expect(read.onboardingCompleted, isTrue);
      expect(read.updatedAt, 123456);
    });

    test('EmergencyContact and Trip round-trip', () async {
      final contact = EmergencyContact(
        id: 'c1',
        name: 'Mona',
        phoneE164: '+201200000000',
        phoneDisplay: '01200000000',
        priority: 1,
        relationship: 'Sister',
        createdAt: 10,
        updatedAt: 20,
      );
      await db.contactsBox.put(contact.id, contact);
      final readContact = db.contactsBox.get('c1')!;
      expect(readContact.name, 'Mona');
      expect(readContact.phoneE164, '+201200000000');
      expect(readContact.priority, 1);
      expect(readContact.relationship, 'Sister');

      final trip = Trip(
        id: 't1',
        startedAt: 100,
        endedAt: 200,
        startLat: 30.1,
        startLng: 31.2,
        endLat: 30.2,
        endLng: 31.3,
        lastLat: 30.15,
        lastLng: 31.25,
        lastCheckpointAt: 150,
        distanceM: 1200.5,
        maxSpeedMps: 22.0,
        accidentCount: 1,
        status: TripStatus.completed,
        updatedAt: 210,
      );
      await db.tripsBox.put(trip.id, trip);
      final readTrip = db.tripsBox.get('t1')!;
      expect(readTrip.distanceM, 1200.5);
      expect(readTrip.maxSpeedMps, 22.0);
      expect(readTrip.status, TripStatus.completed);
      expect(readTrip.lastCheckpointAt, 150);
    });

    test('Accident and EmergencyAlert round-trip including sync fields',
        () async {
      final accident = Accident(
        id: 'a1',
        tripId: 't1',
        detectedAt: 1000,
        eventClass: EventClass.crash,
        confidence: 0.93,
        severity: Severity.severe,
        modelName: 'cnn_v6_10',
        modelVersion: '6.10',
        detectionSource: DetectionSource.aiCnn,
        peakAccelG: 4.2,
        lat: 30.0,
        lng: 31.2,
        locationAccuracyM: 12,
        locationTimestamp: 990,
        locationSource: LocationSource.fresh,
        speedMps: 22,
        status: AccidentStatus.countdown,
        triggerReason: TriggerReason.none,
        countdownSec: 10,
        countdownStartedAt: 1001,
        alertSummary: AlertSummary.pending,
        repeatCount: 2,
        referenceCode: 'A1B2',
        updatedAt: 2000,
        deletedAt: 3000,
      );
      await db.accidentsBox.put(accident.id, accident);
      final readAccident = db.accidentsBox.get('a1')!;
      expect(readAccident.eventClass, EventClass.crash);
      expect(readAccident.status, AccidentStatus.countdown);
      expect(readAccident.countdownSec, 10);
      expect(readAccident.repeatCount, 2);
      expect(readAccident.referenceCode, 'A1B2');
      expect(readAccident.updatedAt, 2000);
      expect(readAccident.deletedAt, 3000);

      final alert = EmergencyAlert(
        id: EmergencyAlert.buildId(
          accidentId: 'a1',
          contactId: 'c1',
          channel: AlertChannel.sms,
          kind: AlertKind.initial,
        ),
        accidentId: 'a1',
        contactId: 'c1',
        contactNameSnapshot: 'Mona',
        phoneSnapshot: '+201200000000',
        channel: AlertChannel.sms,
        kind: AlertKind.initial,
        message: 'Accident at ... #A1B2',
        status: AlertStatus.failed,
        retryCount: 3,
        nextRetryAt: 5000,
        createdAt: 4000,
        lastAttemptAt: 4500,
        errorCode: 'NO_SERVICE',
        errorMessage: 'no signal',
        updatedAt: 6000,
      );
      await db.alertsBox.put(alert.id, alert);
      final readAlert = db.alertsBox.get(alert.id)!;
      expect(readAlert.status, AlertStatus.failed);
      expect(readAlert.retryCount, 3);
      expect(readAlert.nextRetryAt, 5000);
      expect(readAlert.errorCode, 'NO_SERVICE');
      expect(readAlert.updatedAt, 6000);
      expect(readAlert.phoneSnapshot, '+201200000000');
    });

    test('LogEntry and DebugWindow round-trip', () async {
      final log = LogEntry(
        id: 'l1',
        at: 123,
        level: LogLevel.warning,
        tag: 'db',
        message: 'box recovered',
        accidentId: 'a1',
      );
      await db.logBox!.put(log.id, log);
      final readLog = await db.logBox!.get('l1');
      expect(readLog!.level, LogLevel.warning);
      expect(readLog.message, 'box recovered');

      await db.openDebugWindowsBox();
      final window = DebugWindow(
        accidentId: 'a1',
        capturedAt: 100,
        sampleRateHz: 50,
        channels: const ['ax', 'ay', 'az'],
        data: Uint8List.fromList([1, 2, 3, 4]),
      );
      await db.debugWindowsBox!.put('a1', window);
      final readWindow = await db.debugWindowsBox!.get('a1');
      expect(readWindow!.channels, ['ax', 'ay', 'az']);
      expect(readWindow.data, [1, 2, 3, 4]);
    });
  });

  group('AppDatabase', () {
    late Directory tempDir;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_db_');
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('opens critical boxes, creates meta and marks crash state', () async {
      final db = await AppDatabase.init(directory: tempDir.path);
      expect(db.settingsBox.isOpen, isTrue);
      expect(db.contactsBox.isOpen, isTrue);
      expect(db.accidentsBox.isOpen, isTrue);
      expect(db.alertsBox.isOpen, isTrue);
      expect(db.metaBox.isOpen, isTrue);
      expect(db.recoveredBoxes, isEmpty);

      expect(db.meta.installId, isNotNull);
      expect(db.meta.installId!.length, greaterThan(10));
      expect(db.meta.schemaVersion, AppDatabase.currentSchemaVersion);
      expect(db.meta.cleanShutdown, isFalse);

      await db.meta.setOwnerUserId('user-1');
      await db.meta.setLastPushAtMs('contacts', 1234);
      await db.meta.setLastPullCursor('contacts', '2026-01-01T00:00:00Z');
      await db.meta.setLastFullRestoreAt(999);
      await db.meta.setLastSyncOkAt(1000);

      expect(db.meta.ownerUserId, 'user-1');
      expect(db.meta.lastPushAtMsFor('contacts'), 1234);
      expect(db.meta.lastPullCursorFor('contacts'), '2026-01-01T00:00:00Z');
      expect(db.meta.lastFullRestoreAt, 999);
      expect(db.meta.lastSyncOkAt, 1000);

      await db.close();
      final reopenedMeta = await Hive.openBox<dynamic>(BoxNames.meta);
      expect(reopenedMeta.get(MetaKeys.cleanShutdown), isTrue);
      await reopenedMeta.close();
    });

    test('recreates a corrupt box and keeps starting', () async {
      final first = await AppDatabase.init(directory: tempDir.path);
      await first.contactsBox.put(
        'c1',
        EmergencyContact(
          id: 'c1',
          name: 'Mona',
          phoneE164: '+201200000000',
          phoneDisplay: '01200000000',
          priority: 1,
        ),
      );
      await first.close();
      await Hive.close();

      final file = File(p.join(tempDir.path, 'contactsbox.hive'));
      expect(await file.exists(), isTrue);
      await _corruptFirstFrame(file.path);

      final second = await AppDatabase.init(directory: tempDir.path);
      expect(second.contactsBox.isEmpty, isTrue);
      expect(
        second.recoveredBoxes.any((r) => r.boxName == BoxNames.contacts),
        isTrue,
      );
      expect(second.settingsBox.isOpen, isTrue);
      expect(second.metaBox.isOpen, isTrue);

      final quarantined = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('contactsbox.corrupt-'))
          .toList();
      expect(quarantined, isNotEmpty);

      await second.close();
    });

    test('rebuilds settings and contacts from the emergency snapshot',
        () async {
      final first = await AppDatabase.init(directory: tempDir.path);
      await first.settingsBox.put(
        SettingsKeys.singleton,
        AppSettings(countdownSec: 30),
      );
      await first.contactsBox.put(
        'old',
        EmergencyContact(
          id: 'old',
          name: 'Old',
          phoneE164: '+201000000000',
          phoneDisplay: '01000000000',
          priority: 1,
        ),
      );
      await first.close();
      await Hive.close();

      await File(p.join(tempDir.path, NativeFiles.emergencySnapshot))
          .writeAsString(
        jsonEncode({
          'version': 1,
          'writtenAt': 1767000000000,
          'settings': {
            'countdownSec': 12,
            'alertPolicy': 1,
            'immediateAlertThreshold': 0.9,
            'maxRetries': 8,
            'sendCancellationUpdate': true,
            'userDisplayName': 'Beshoy',
            'languageCode': 'en',
          },
          'contacts': [
            {
              'id': 'c9',
              'name': 'Restored',
              'phoneE164': '+201500000000',
              'priority': 1,
            },
          ],
        }),
      );

      for (final name in ['settingsbox.hive', 'contactsbox.hive']) {
        await _corruptFirstFrame(p.join(tempDir.path, name));
      }

      final second = await AppDatabase.init(directory: tempDir.path);
      final settings = second.settingsBox.get(SettingsKeys.singleton)!;
      expect(settings.countdownSec, 12);
      expect(settings.languageCode, 'en');
      expect(settings.userDisplayName, 'Beshoy');

      final contact = second.contactsBox.get('c9')!;
      expect(contact.name, 'Restored');
      expect(contact.phoneE164, '+201500000000');
      expect(second.recoveredBoxes.length, greaterThanOrEqualTo(2));
      expect(
        second.recoveredBoxes.every(
          (r) => r.restoredFromSnapshot || r.boxName != BoxNames.contacts,
        ),
        isTrue,
      );

      await second.close();
    });

    test('deferred boxes open after the critical ones', () async {
      final db = await AppDatabase.init(directory: tempDir.path);
      expect(() => db.tripsBox, throwsStateError);
      await db.openDeferredBoxes();
      expect(db.tripsBox.isOpen, isTrue);
      expect(db.logBox, isNotNull);
      await db.close();
    });
  });
}
