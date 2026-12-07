import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/emergency_controller.dart';
import 'package:risk_drive/emergency/sms_launcher.dart';

import '../features/memory_local_data.dart';

class _FakeSmsLauncher implements SmsLauncher {
  @override
  Future<bool> openComposer(
          {required String phone, required String body}) async =>
      true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late LocalData local;
  late EmergencyController controller;

  setUp(() async {
    await Hive.close();
    tempDir = await Directory.systemTemp.createTemp('resqdrive_recovery_');
    local = await openMemoryLocalData(tempDir.path);
    await local.settings.update((s) => s.copyWith(countdownSec: 10));
    final c = await local.contacts.add('Mona', '01234567890');
    expect(c.isSuccess, isTrue);
    controller =
        EmergencyController(localData: local, smsLauncher: _FakeSmsLauncher());
  });

  tearDown(() async {
    await controller.dispose();
    await Hive.close();
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test(
      'restart with pending countdown within window triggers and creates alerts once',
      () async {
    final a = await local.accidents.recordDetected(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 0.9,
        severity: Severity.severe,
        detectionSource: DetectionSource.aiCnn,
      ),
    );
    await local.accidents.markCountdownStarted(a.id, 10);

    final report = await local.recovery.run();
    expect(report.triggeredAccidents, 1);
    expect(report.awaitingInitialAlerts, contains(a.id));

    await controller.recoverPendingAlerts();
    await controller.recoverPendingAlerts(); // duplicate invocation

    final alerts = local.alerts
        .forAccident(a.id)
        .where((x) => x.kind == AlertKind.initial)
        .toList();
    expect(alerts.length, 1);
    expect(alerts.single.status, AlertStatus.queued);
    expect(local.accidents.byId(a.id)!.status, AccidentStatus.alertTriggered);
  });

  test(
      'restart after countdown expiry marks expired and does not create alerts',
      () async {
    final old = DateTime.now()
        .subtract(const Duration(minutes: 30))
        .millisecondsSinceEpoch;
    final accident = Accident(
      id: 'expired-1',
      detectedAt: old,
      eventClass: EventClass.crash,
      confidence: 0.9,
      severity: Severity.severe,
      detectionSource: DetectionSource.aiCnn,
      status: AccidentStatus.countdown,
      countdownSec: 10,
      countdownStartedAt: old,
      triggerReason: TriggerReason.none,
      alertSummary: AlertSummary.none,
      updatedAt: old,
    );
    await Hive.box<Accident>('accidentsBox').put(accident.id, accident);

    final report = await local.recovery.run();
    expect(report.expiredAccidents, 1);
    await controller.recoverPendingAlerts();

    expect(local.accidents.byId('expired-1')!.status, AccidentStatus.expired);
    expect(local.alerts.forAccident('expired-1'), isEmpty);
  });

  test('restart after cancellation does not create alerts', () async {
    final a = await local.accidents.recordDetected(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 0.9,
        severity: Severity.severe,
        detectionSource: DetectionSource.aiCnn,
      ),
    );
    await local.accidents.markCountdownStarted(a.id, 10);
    await local.accidents.cancel(a.id);

    await local.recovery.run();
    await controller.recoverPendingAlerts();

    expect(local.accidents.byId(a.id)!.status, AccidentStatus.cancelled);
    expect(local.alerts.forAccident(a.id), isEmpty);
  });

  test('restart after composer opened keeps honest status', () async {
    final a = await local.accidents.recordDetected(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 0.9,
        severity: Severity.severe,
        detectionSource: DetectionSource.aiCnn,
      ),
    );
    await local.accidents.markCountdownStarted(a.id, 10);
    await local.accidents
        .markAlertTriggered(a.id, TriggerReason.countdownExpired);
    final created = await local.alerts.createForAccident(
      a,
      local.contacts.activeOrdered(),
      'msg',
    );
    await local.alerts.claimForSending(created.single.id);
    await local.alerts.markComposerOpened(created.single.id);

    await local.recovery.run();
    await controller
        .recoverPendingAlerts(); // should not duplicate or change status

    final alert = local.alerts.forAccident(a.id).single;
    expect(alert.status, AlertStatus.composerOpened);
    expect(alert.sentAt, isNull);
  });

  test(
      'missing incident during recovery does not crash and no duplicate alerts',
      () async {
    // Alert exists but accident missing - should be safe to read.
    final orphan = EmergencyAlert(
      id: 'orphan',
      accidentId: 'missing-accident',
      contactId: 'c1',
      contactNameSnapshot: 'X',
      phoneSnapshot: '+201234567890',
      channel: AlertChannel.sms,
      kind: AlertKind.initial,
      message: 'msg',
      status: AlertStatus.queued,
      createdAt: 1,
      updatedAt: 1,
    );
    await Hive.box<EmergencyAlert>('alertsBox').put(orphan.id, orphan);

    await local.recovery.run();
    await controller.recoverPendingAlerts();

    final alerts = Hive.box<EmergencyAlert>('alertsBox').values.toList();
    expect(alerts.length, 1);
    expect(alerts.single.id, 'orphan');
  });

  test('existing alerts prevent duplicate creation on repeated recovery',
      () async {
    final a = await local.accidents.recordDetected(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 0.9,
        severity: Severity.severe,
        detectionSource: DetectionSource.aiCnn,
      ),
    );
    await local.accidents.markCountdownStarted(a.id, 10);
    await local.accidents
        .markAlertTriggered(a.id, TriggerReason.recoveryAfterRestart);
    await controller.recoverPendingAlerts();
    await controller.recoverPendingAlerts();
    expect(
        local.alerts
            .forAccident(a.id)
            .where((x) => x.kind == AlertKind.initial)
            .length,
        1);
  });
}
