import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/util/backoff.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('repositories', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late ContactsRepository contacts;
    late TripRepository trips;
    late AccidentRepository accidents;
    late AlertRepository alerts;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_repo_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      contacts = ContactsRepository(db);
      trips = TripRepository(db);
      accidents = AccidentRepository(db);
      // Zero backoff makes retries immediately due, so retry tests are
      // deterministic; the backoff windows themselves are covered by
      // phase1_test.dart.
      alerts = AlertRepository(
        db,
        backoff: Backoff(
          base: Duration.zero,
          cap: Duration.zero,
          jitterRatio: 0,
        ),
      );
      await settings.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Future<EmergencyContact> addContact(String name, String phone) async {
      final result = await contacts.add(name, phone);
      expect(result.isSuccess, isTrue, reason: result.error?.toString());
      return result.value;
    }

    DetectionResult crashDetection({double confidence = 0.95}) =>
        DetectionResult(
          eventClass: EventClass.crash,
          confidence: confidence,
          modelName: 'cnn_test',
          modelVersion: '1.0',
          peakAccelG: 4.2,
          severity: Severity.severe,
        );

    Future<(Accident, List<EmergencyAlert>)> seedAlertableAccident() async {
      final first = await addContact('Mona', '01200000000');
      final second = await addContact('Ali', '01000000000');
      final accident = await accidents.recordDetected(crashDetection());
      await accidents.markAlertTriggered(
        accident.id,
        TriggerReason.countdownExpired,
      );
      final created = await alerts.createForAccident(
        accident,
        [first, second],
        'Accident #${accident.referenceCode}',
      );
      return (accident, created);
    }

    group('SettingsRepository', () {
      test('creates defaults and clamps unsafe values on update', () async {
        expect(settings.current.countdownSec, 10);
        expect(settings.current.maxRetries, 8);
        final before = settings.current.updatedAt;

        await settings.update(
          (s) => s.copyWith(
            countdownSec: 1,
            detectionThreshold: 2,
            immediateAlertThreshold: -1,
            maxRetries: 3,
          ),
        );

        final current = settings.current;
        expect(current.countdownSec, 5);
        expect(current.detectionThreshold, 1.0);
        expect(current.immediateAlertThreshold, 0.0);
        expect(current.maxRetries, 3);
        expect(current.updatedAt, greaterThanOrEqualTo(before));
      });
    });

    group('ContactsRepository', () {
      test('add normalizes phone, assigns priorities and rejects duplicates',
          () async {
        final first = await addContact('Mona', '01200000000');
        expect(first.phoneE164, '+201200000000');
        expect(first.phoneDisplay, '01200000000');
        expect(first.priority, 1);

        final second = await addContact('Ali', '+20 100 000 0000');
        expect(second.phoneE164, '+201000000000');
        expect(second.priority, 2);
        expect(
          contacts.activeOrdered().map((c) => c.id),
          [first.id, second.id],
        );

        final duplicate = await contacts.add('Other', '0120 000 0000');
        expect(duplicate.isFailure, isTrue);
        expect(duplicate.error!.code, ResultErrorCode.duplicatePhone);

        final invalidPhone = await contacts.add('Bad', '123');
        expect(invalidPhone.error!.code, ResultErrorCode.invalidPhone);

        final emptyName = await contacts.add('   ', '01000000000');
        expect(emptyName.error!.code, ResultErrorCode.invalidName);
      });

      test('at most five active contacts; remove is a soft delete and renumbers',
          () async {
        for (var i = 0; i < 5; i++) {
          await addContact('C$i', '0120000000$i');
        }
        final sixth = await contacts.add('C5', '01200000005');
        expect(sixth.isFailure, isTrue);
        expect(sixth.error!.code, ResultErrorCode.maxActiveContacts);

        final removed = contacts.activeOrdered().first;
        await contacts.remove(removed.id);
        expect(contacts.byId(removed.id), isNull);
        expect(contacts.all().any((c) => c.id == removed.id), isFalse);
        expect(contacts.activeOrdered().length, 4);
        expect(
          contacts.activeOrdered().map((c) => c.priority),
          [1, 2, 3, 4],
        );

        final added = await addContact('C6', '01200000006');
        expect(added.priority, 5);
      });

      test('reorder rewrites unique priorities 1..N', () async {
        final a = await addContact('A', '01200000000');
        final b = await addContact('B', '01200000001');
        final c = await addContact('C', '01200000002');

        await contacts.reorder([c.id, a.id]);

        final ordered = contacts.activeOrdered();
        expect(ordered.map((x) => x.id), [c.id, a.id, b.id]);
        expect(ordered.map((x) => x.priority), [1, 2, 3]);
        await expectLater(
          contacts.reorder([a.id, a.id]),
          throwsArgumentError,
        );
      });

      test('update validates and preserves priority', () async {
        final contact = await addContact('A', '01200000000');
        final result = await contacts.update(
          contact.copyWith(
            name: 'Aya',
            phoneE164: '01000000000',
            phoneDisplay: '01000000000',
          ),
        );

        expect(result.isSuccess, isTrue);
        final read = contacts.byId(contact.id)!;
        expect(read.name, 'Aya');
        expect(read.phoneE164, '+201000000000');
        expect(read.priority, 1);
      });
    });

    group('TripRepository', () {
      test('start, incremental checkpoints, end and summary', () async {
        final trip = await trips.start(lat: 30, lng: 31);
        expect(trip.status, TripStatus.active);
        expect(db.meta.activeTripId, trip.id);

        await trips.checkpoint(
          trip.id,
          lat: 30.1,
          lng: 31.1,
          distanceM: 100,
          maxSpeedMps: 20,
        );
        await trips.checkpoint(trip.id, distanceM: 50, maxSpeedMps: 15);

        final mid = trips.byId(trip.id)!;
        expect(mid.distanceM, 150);
        expect(mid.maxSpeedMps, 20);
        expect(mid.lastLat, 30.1);

        await trips.end(trip.id, lat: 30.2, lng: 31.2);
        final done = trips.byId(trip.id)!;
        expect(done.status, TripStatus.completed);
        expect(done.endedAt, isNotNull);
        expect(db.meta.activeTripId, isNull);

        await accidents.recordDetected(crashDetection(), tripId: trip.id);
        final summary = trips.summary();
        expect(summary.tripCount, 1);
        expect(summary.accidentCount, 1);
        expect(summary.lastTrip!.id, trip.id);
      });
    });

    group('AccidentRepository', () {
      test('near miss is stored as loggedOnly and never alerts', () async {
        final near = await accidents.recordDetected(
          const DetectionResult(
            eventClass: EventClass.nearMiss,
            confidence: 0.6,
          ),
        );
        expect(near.status, AccidentStatus.loggedOnly);
        expect(near.isCrashLike, isFalse);

        final contact = await addContact('Mona', '01200000000');
        final created = await alerts.createForAccident(near, [contact], 'msg');
        expect(created, isEmpty);
      });

      test('countdown and alertTriggered are compare-and-set', () async {
        final accident = await accidents.recordDetected(crashDetection());
        expect(accident.status, AccidentStatus.detected);
        expect(accident.referenceCode.length, greaterThanOrEqualTo(4));

        expect(await accidents.markCountdownStarted(accident.id, 99), isTrue);
        expect(accidents.byId(accident.id)!.status, AccidentStatus.countdown);
        expect(accidents.byId(accident.id)!.countdownSec, 30);
        expect(await accidents.markCountdownStarted(accident.id, 10), isFalse);

        final results = await Future.wait([
          for (var i = 0; i < 20; i++)
            accidents.markAlertTriggered(
              accident.id,
              TriggerReason.countdownExpired,
            ),
        ]);
        expect(results.where((won) => won).length, 1);
        expect(
          await accidents.markAlertTriggered(
            accident.id,
            TriggerReason.manualSos,
          ),
          isFalse,
        );
        expect(await accidents.cancel(accident.id), isFalse);

        final read = accidents.byId(accident.id)!;
        expect(read.status, AccidentStatus.alertTriggered);
        expect(read.triggerReason, TriggerReason.countdownExpired);
      });

      test('cancel works only before the alert is triggered', () async {
        final accident = await accidents.recordDetected(crashDetection());
        expect(await accidents.cancel(accident.id), isTrue);
        expect(accidents.byId(accident.id)!.status, AccidentStatus.cancelled);
        expect(await accidents.cancel(accident.id), isFalse);
        expect(
          await accidents.markAlertTriggered(
            accident.id,
            TriggerReason.manualSos,
          ),
          isFalse,
        );
      });

      test('cooldown merges same-trip and null-trip repeat impacts', () async {
        final trip = await trips.start();
        final first = await accidents.recordDetected(
          crashDetection(),
          tripId: trip.id,
        );
        final second = await accidents.recordDetected(
          crashDetection(confidence: 0.99),
          tripId: trip.id,
        );

        expect(second.id, first.id);
        expect(second.repeatCount, 1);
        expect(second.confidence, 0.99);
        expect(accidents.all().length, 1);

        final otherTrip = await accidents.recordDetected(
          crashDetection(),
          tripId: 'another-trip',
        );
        expect(otherTrip.id, isNot(first.id));

        final noTrip1 = await accidents.recordDetected(crashDetection());
        final noTrip2 = await accidents.recordDetected(crashDetection());
        expect(noTrip2.id, noTrip1.id);
        expect(noTrip2.repeatCount, 1);
        expect(accidents.all().length, 3);
      });

      test('updateLocation stores a fresher fix', () async {
        final accident = await accidents.recordDetected(crashDetection());
        await accidents.updateLocation(
          accident.id,
          const GpsFix(
            lat: 30.05,
            lng: 31.25,
            accuracyM: 8,
            timestampMs: 1234,
            speedMps: 12,
            source: LocationSource.fresh,
          ),
        );

        final read = accidents.byId(accident.id)!;
        expect(read.lat, 30.05);
        expect(read.lng, 31.25);
        expect(read.locationAccuracyM, 8);
        expect(read.locationTimestamp, 1234);
        expect(read.locationSource, LocationSource.fresh);
        expect(read.speedMps, 12);
      });

      test('only an alertTriggered accident can be resolved', () async {
        final accident = await accidents.recordDetected(crashDetection());
        await accidents.markResolved(accident.id);
        expect(accidents.byId(accident.id)!.status, AccidentStatus.detected);

        await accidents.markAlertTriggered(
          accident.id,
          TriggerReason.immediatePolicy,
        );
        await accidents.markResolved(accident.id);
        expect(accidents.byId(accident.id)!.status, AccidentStatus.resolved);
      });
    });

    group('AlertRepository', () {
      test('createForAccident is deterministic and idempotent', () async {
        final first = await addContact('Mona', '01200000000');
        final second = await addContact('Ali', '01000000000');
        final accident = await accidents.recordDetected(crashDetection());

        final created = await alerts.createForAccident(
          accident,
          [second, first],
          'Accident message',
        );
        expect(created.length, 2);
        expect(created.map((a) => a.contactId).toSet(), {first.id, second.id});
        for (final alert in created) {
          expect(alert.channel, AlertChannel.sms);
          expect(alert.kind, AlertKind.initial);
          expect(alert.status, AlertStatus.queued);
          expect(alert.phoneSnapshot, isNotEmpty);
          expect(
            alert.id,
            EmergencyAlert.buildId(
              accidentId: accident.id,
              contactId: alert.contactId,
              channel: AlertChannel.sms,
              kind: AlertKind.initial,
            ),
          );
        }

        final again = await alerts.createForAccident(
          accident,
          [first, second],
          'Accident message',
        );
        expect(again, isEmpty);
        expect(alerts.forAccident(accident.id).length, 2);
        expect(
          accidents.byId(accident.id)!.alertSummary,
          AlertSummary.pending,
        );
      });

      test('claimForSending has exactly one winner', () async {
        final (accident, created) = await seedAlertableAccident();
        final id = created.first.id;

        final results = await Future.wait([
          for (var i = 0; i < 20; i++) alerts.claimForSending(id),
        ]);

        expect(results.where((won) => won).length, 1);
        final read = alerts
            .forAccident(accident.id)
            .firstWhere((alert) => alert.id == id);
        expect(read.status, AlertStatus.sending);
        expect(read.lastAttemptAt, isNotNull);
        expect(read.nextRetryAt, isNull);
      });

      test('sent and delivered transitions refresh the summary', () async {
        final (accident, created) = await seedAlertableAccident();
        final firstId = created[0].id;
        final secondId = created[1].id;

        expect(await alerts.claimForSending(firstId), isTrue);
        await alerts.markSent(firstId);
        expect(
          alerts
              .forAccident(accident.id)
              .firstWhere((alert) => alert.id == firstId)
              .status,
          AlertStatus.sentToCarrier,
        );
        expect(
          accidents.byId(accident.id)!.alertSummary,
          AlertSummary.partial,
        );

        await alerts.markDelivered(firstId);
        expect(await alerts.claimForSending(secondId), isTrue);
        await alerts.markSent(secondId);
        await alerts.markDelivered(secondId);

        expect(
          accidents.byId(accident.id)!.alertSummary,
          AlertSummary.sent,
        );
        expect(
          alerts.forAccident(accident.id).every(
                (alert) => alert.status == AlertStatus.delivered,
              ),
          isTrue,
        );
      });

      test('failure schedules a retry and due() respects nextRetryAt',
          () async {
        final (accident, created) = await seedAlertableAccident();
        final id = created.first.id;

        expect(await alerts.claimForSending(id), isTrue);
        await alerts.markFailed(id, code: 'NO_SERVICE', message: 'no signal');

        final failed = alerts
            .forAccident(accident.id)
            .firstWhere((alert) => alert.id == id);
        expect(failed.status, AlertStatus.failed);
        expect(failed.retryCount, 1);
        expect(failed.nextRetryAt, isNotNull);
        expect(failed.errorCode, 'NO_SERVICE');
        expect(failed.errorMessage, 'no signal');

        expect(
          alerts.due(failed.nextRetryAt! - 1).any((a) => a.id == id),
          isFalse,
        );
        expect(
          alerts.due(failed.nextRetryAt!).any((a) => a.id == id),
          isTrue,
        );

        expect(await alerts.claimForSending(id), isTrue);
        expect(
          alerts
              .forAccident(accident.id)
              .firstWhere((alert) => alert.id == id)
              .status,
          AlertStatus.sending,
        );
      });

      test('retries stop at maxRetries and become abandoned', () async {
        await settings.update((s) => s.copyWith(maxRetries: 2));
        final (accident, created) = await seedAlertableAccident();
        final id = created.first.id;

        expect(await alerts.claimForSending(id), isTrue);
        await alerts.markFailed(id, code: 'NO_SERVICE');
        expect(
          alerts
              .forAccident(accident.id)
              .firstWhere((alert) => alert.id == id)
              .status,
          AlertStatus.failed,
        );

        expect(await alerts.claimForSending(id), isTrue);
        await alerts.markFailed(id, code: 'NO_SERVICE');

        final abandoned = alerts
            .forAccident(accident.id)
            .firstWhere((alert) => alert.id == id);
        expect(abandoned.status, AlertStatus.abandoned);
        expect(abandoned.retryCount, 2);
        expect(abandoned.nextRetryAt, isNull);
        expect(await alerts.claimForSending(id), isFalse);
      });

      test('all abandoned alerts set the accident summary to failed', () async {
        await settings.update((s) => s.copyWith(maxRetries: 1));
        final (accident, created) = await seedAlertableAccident();

        for (final alert in created) {
          expect(await alerts.claimForSending(alert.id), isTrue);
          await alerts.markFailed(alert.id, code: 'NO_SERVICE');
        }

        expect(
          accidents.byId(accident.id)!.alertSummary,
          AlertSummary.failed,
        );
      });

      test('cancelPendingFor cancels queued and failed alerts', () async {
        final (accident, created) = await seedAlertableAccident();
        final firstId = created[0].id;
        final secondId = created[1].id;

        expect(await alerts.claimForSending(firstId), isTrue);
        await alerts.markFailed(firstId, code: 'NO_SERVICE');

        await alerts.cancelPendingFor(accident.id);

        final all = alerts.forAccident(accident.id);
        expect(
          all.every((alert) => alert.status == AlertStatus.cancelled),
          isTrue,
        );
        expect(all.every((alert) => alert.nextRetryAt == null), isTrue);
        expect(alerts.due(DateTime.now().millisecondsSinceEpoch + 1000000),
            isEmpty);
        expect(await alerts.claimForSending(secondId), isFalse);
        expect(accidents.byId(accident.id)!.alertSummary, AlertSummary.none);
      });

      test('watchForAccident emits the current list and later changes',
          () async {
        final (accident, created) = await seedAlertableAccident();

        // take(2) closes the stream itself after the initial emission and the
        // write, so the test never waits on a manual subscription cancel.
        final emissionsFuture =
            alerts.watchForAccident(accident.id).take(2).toList();

        await Future<void>.delayed(const Duration(milliseconds: 50));
        await alerts.claimForSending(created.first.id);
        final emissions =
            await emissionsFuture.timeout(const Duration(seconds: 5));

        expect(emissions.length, 2);
        expect(emissions.first.length, 2);
        expect(
          emissions.last
              .firstWhere((alert) => alert.id == created.first.id)
              .status,
          AlertStatus.sending,
        );
      });
    });
  });

  group('LocalData', () {
    late Directory tempDir;
    late LocalData local;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_local_');
      local = await LocalData.open(directory: tempDir.path);
    });

    tearDown(() async {
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('opens repositories and default settings without exposing boxes',
        () async {
      expect(local.settings.current.countdownSec, 10);
      expect(local.contacts.activeOrdered(), isEmpty);
      expect(local.hadRecovery, isFalse);
      expect(local.recoveredBoxNames, isEmpty);

      final added = await local.contacts.add('Mona', '01200000000');
      expect(added.isSuccess, isTrue);
      expect(local.contacts.activeOrdered().single.name, 'Mona');

      final trip = await local.trips.start(lat: 30, lng: 31);
      expect(local.trips.byId(trip.id), isNotNull);
    });
  });
}
