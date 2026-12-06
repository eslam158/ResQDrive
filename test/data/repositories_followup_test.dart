import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/util/backoff.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AlertRepository.createFollowUp', () {
    late Directory tempDir;
    late AppDatabase db;
    late SettingsRepository settings;
    late ContactsRepository contacts;
    late AccidentRepository accidents;
    late AlertRepository alerts;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_followup_');
      db = await AppDatabase.init(directory: tempDir.path, openDeferred: true);
      settings = SettingsRepository(db);
      contacts = ContactsRepository(db);
      accidents = AccidentRepository(db);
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

    Future<Accident> seedAccident() async {
      final accident = await accidents.recordDetected(
        const DetectionResult(
          eventClass: EventClass.crash,
          confidence: 0.95,
          severity: Severity.severe,
        ),
      );
      await accidents.markAlertTriggered(
        accident.id,
        TriggerReason.countdownExpired,
      );
      return accident;
    }

    test('only contacts whose initial alert reached the carrier get a follow-up',
        () async {
      final sent = await addContact('Sent', '01200000000');
      final delivered = await addContact('Delivered', '01000000000');
      final queued = await addContact('Queued', '01100000000');
      final accident = await seedAccident();

      final initial = await alerts.createForAccident(
        accident,
        [sent, delivered, queued],
        'Accident #${accident.referenceCode}',
      );
      expect(initial.length, 3);

      final sentId = EmergencyAlert.buildId(
        accidentId: accident.id,
        contactId: sent.id,
        channel: AlertChannel.sms,
        kind: AlertKind.initial,
      );
      final deliveredId = EmergencyAlert.buildId(
        accidentId: accident.id,
        contactId: delivered.id,
        channel: AlertChannel.sms,
        kind: AlertKind.initial,
      );
      await alerts.markSent(sentId);
      await alerts.markDelivered(deliveredId);

      final created = await alerts.createFollowUp(
        accident,
        kind: AlertKind.cancellation,
        message: 'False alarm #${accident.referenceCode}',
      );

      expect(created.length, 2);
      expect(
        created.map((alert) => alert.contactId).toSet(),
        {sent.id, delivered.id},
      );
      expect(
        created.every((alert) => alert.kind == AlertKind.cancellation),
        isTrue,
      );
      expect(
        created.every((alert) => alert.status == AlertStatus.queued),
        isTrue,
      );
      expect(
        created.every((alert) => alert.message.startsWith('False alarm')),
        isTrue,
      );

      final again = await alerts.createFollowUp(
        accident,
        kind: AlertKind.cancellation,
        message: 'False alarm #${accident.referenceCode}',
      );
      expect(again, isEmpty, reason: 'deterministic keys are idempotent');

      final update = await alerts.createFollowUp(
        accident,
        kind: AlertKind.update,
        message: 'Update #${accident.referenceCode}',
      );
      expect(update.length, 2);
      expect(alerts.forAccident(accident.id).length, 3 + 2 + 2);
    });

    test('rejects AlertKind.initial', () async {
      final accident = await seedAccident();
      expect(
        () => alerts.createFollowUp(
          accident,
          kind: AlertKind.initial,
          message: 'not allowed',
        ),
        throwsArgumentError,
      );
    });

    test('follow-ups do not change the initial alert summary', () async {
      final first = await addContact('Mona', '01200000000');
      final accident = await seedAccident();
      final initial = await alerts.createForAccident(
        accident,
        [first],
        'Accident #${accident.referenceCode}',
      );
      await alerts.markSent(initial.single.id);
      expect(accidents.byId(accident.id)!.alertSummary, AlertSummary.sent);

      final followUp = await alerts.createFollowUp(
        accident,
        kind: AlertKind.cancellation,
        message: 'Cancelled',
      );
      expect(followUp.length, 1);

      // A failed follow-up refreshes the summary; it must still describe the
      // delivered initial alert, not the follow-up.
      expect(await alerts.claimForSending(followUp.single.id), isTrue);
      await alerts.markFailed(followUp.single.id, code: 'NO_SERVICE');
      expect(accidents.byId(accident.id)!.alertSummary, AlertSummary.sent);
    });

    test('keeps the initial snapshot after the contact is deleted', () async {
      final contact = await addContact('Mona', '01200000000');
      final accident = await seedAccident();
      final initial = await alerts.createForAccident(
        accident,
        [contact],
        'Accident #${accident.referenceCode}',
      );
      await alerts.markSent(initial.single.id);
      await contacts.remove(contact.id);

      final followUp = await alerts.createFollowUp(
        accident,
        kind: AlertKind.update,
        message: 'Update',
      );
      expect(followUp.length, 1);
      expect(followUp.single.contactNameSnapshot, 'Mona');
      expect(followUp.single.phoneSnapshot, '+201200000000');
    });
  });
}
