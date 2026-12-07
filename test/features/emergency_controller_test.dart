import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/emergency_controller.dart';
import 'package:risk_drive/emergency/location_service.dart';
import 'package:risk_drive/emergency/sms_launcher.dart';

import 'memory_local_data.dart';

class _FakeSmsLauncher implements SmsLauncher {
  bool result = true;
  final List<({String phone, String body})> calls =
      <({String phone, String body})>[];

  @override
  Future<bool> openComposer({
    required String phone,
    required String body,
  }) async {
    calls.add((phone: phone, body: body));
    return result;
  }
}

/// Location is disabled so capturing is a no-op in these tests.
class _DisabledLocationSource implements LocationDataSource {
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    required LocationSettings settings,
  }) =>
      throw UnimplementedError();

  @override
  Future<Position?> getLastKnownPosition() async => null;

  @override
  Stream<Position> getPositionStream({required LocationSettings settings}) =>
      const Stream<Position>.empty();

  @override
  Future<bool> isLocationServiceEnabled() async => false;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
}

Map<String, dynamic> _nativeCrash({
  required int timestamp,
  String source = 'model',
  double probability = 0.93,
}) =>
    <String, dynamic>{
      'type': 'crash',
      'source': source,
      'timestamp': timestamp,
      'crashProbability': probability,
      'lat': 30.0444,
      'lon': 31.2357,
      'accuracyM': 5.0,
      'speedKmh': 60.0,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late LocalData local;
  late _FakeSmsLauncher sms;
  late EmergencyController controller;

  setUp(() async {
    await Hive.close();
    tempDir = await Directory.systemTemp.createTemp('resqdrive_emergency_');
    local = await openMemoryLocalData(tempDir.path);
    await local.settings.update(
      (settings) => settings.copyWith(
        countdownSec: 5,
        alertPolicy: AlertPolicy.countdownAlways,
      ),
    );
    final contact = await local.contacts.add('Mona', '01234567890');
    expect(contact.isSuccess, isTrue, reason: contact.error?.toString());

    sms = _FakeSmsLauncher();
    controller = EmergencyController(
      localData: local,
      smsLauncher: sms,
      locationService: LocationService(
        dataSource: _DisabledLocationSource(),
      ),
    );
  });

  tearDown(() async {
    await controller.dispose();
    await Hive.close();
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {
      // Best effort: a pending snapshot write may still hold the directory.
    }
  });

  test('model crash starts the countdown and is recorded as AI', () async {
    final started = await controller.startFromNative(
      _nativeCrash(timestamp: 1000),
    );

    expect(started, isTrue);
    expect(controller.state.phase, EmergencyPhase.countdown);
    expect(controller.state.remainingSeconds, 5);

    final accidents = local.accidents.all();
    expect(accidents, hasLength(1));
    final accident = accidents.single;
    expect(accident.detectionSource, DetectionSource.aiCnn);
    expect(accident.status, AccidentStatus.countdown);
    expect(accident.lat, 30.0444);
    expect(accident.lng, 31.2357);
  });

  test('rules crash is stored with an unknown detection source', () async {
    await controller.startFromNative(
      _nativeCrash(timestamp: 2000, source: 'rules'),
    );

    expect(
        local.accidents.all().single.detectionSource, DetectionSource.unknown);
  });

  test('a duplicate native event is ignored', () async {
    final event = _nativeCrash(timestamp: 3000);
    expect(await controller.startFromNative(event), isTrue);
    expect(await controller.startFromNative(Map.of(event)), isFalse);
    expect(local.accidents.all(), hasLength(1));
  });

  test('immediate policy skips the countdown for high confidence', () async {
    await local.settings.update(
      (settings) => settings.copyWith(
        alertPolicy: AlertPolicy.immediateOnHighConfidence,
        immediateAlertThreshold: 0.90,
      ),
    );

    await controller.startFromNative(
      _nativeCrash(timestamp: 4000, probability: 0.95),
    );

    expect(controller.state.phase, EmergencyPhase.awaitingConfirmation);
    final accident = local.accidents.all().single;
    expect(accident.status, AccidentStatus.alertTriggered);
    expect(accident.triggerReason, TriggerReason.immediatePolicy);
    expect(local.alerts.forAccident(accident.id).single.status,
        AlertStatus.queued);
  });

  test('manual sending opens composer and records composerOpened (not sent)',
      () async {
    await controller.startFromNative(_nativeCrash(timestamp: 5000));
    await controller.confirmHelp();

    expect(controller.state.phase, EmergencyPhase.helpConfirmed);
    final accident = local.accidents.all().single;
    expect(accident.status, AccidentStatus.alertTriggered);

    final pending = controller.pendingAlerts;
    expect(pending, hasLength(1));
    final result = await controller.sendAlertViaSms(pending.single);
    expect(result.isCompleted, isTrue);

    expect(sms.calls, hasLength(1));
    expect(sms.calls.single.phone, '+201234567890');
    expect(sms.calls.single.body, contains('ResQDrive'));
    final stored = local.alerts.forAccident(accident.id).single;
    expect(stored.status, AlertStatus.composerOpened);
    expect(stored.sentAt, isNull);
    expect(controller.pendingAlerts, isEmpty);
  });

  test('a composer failure marks the alert as failed', () async {
    sms.result = false;
    await controller.startFromNative(_nativeCrash(timestamp: 7000));
    await controller.confirmHelp();

    final alert = controller.pendingAlerts.single;
    final result = await controller.sendAlertViaSms(alert);
    expect(result.isCompleted, isFalse);
    expect(result.outcome, EmergencyActionOutcome.failed);

    final stored =
        local.alerts.forAccident(local.accidents.all().single.id).single;
    expect(stored.status, AlertStatus.failed);
    expect(stored.errorCode, 'SMS_COMPOSER_NOT_OPENED');
  });

  test('cancelling after composer handoff resolves incident safely', () async {
    await controller.startFromNative(_nativeCrash(timestamp: 6000));
    await controller.confirmHelp();
    await controller.sendAlertViaSms(controller.pendingAlerts.single);

    final id = local.accidents.all().single.id;
    final result = await controller.cancel();

    expect(result.isCompleted, isTrue);
    expect(
      controller.state.phase,
      EmergencyPhase.cancelled,
      reason: controller.state.errorMessage,
    );
    expect(local.accidents.byId(id)!.status, AccidentStatus.resolved);

    final alerts = local.alerts.forAccident(id);
    expect(
      alerts.where((alert) => alert.kind == AlertKind.initial).single.status,
      AlertStatus.composerOpened,
    );
    // Cancellation follow-up is only auto-queued for contacts whose initial alert reached carrier.
    // Composer-opened is not proof of carrier handoff.
    expect(
      alerts.where((alert) => alert.kind == AlertKind.cancellation),
      isEmpty,
    );
  });

  test('recovery creates the initial alerts for a triggered accident',
      () async {
    final accident = await local.accidents.recordDetected(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 0.92,
        severity: Severity.severe,
        detectionSource: DetectionSource.aiCnn,
      ),
    );
    await local.accidents.markCountdownStarted(accident.id, 5);
    await local.accidents.markAlertTriggered(
      accident.id,
      TriggerReason.recoveryAfterRestart,
    );

    expect(local.accidents.triggeredWithoutInitialAlerts(), [accident.id]);

    await controller.recoverPendingAlerts();

    expect(local.accidents.triggeredWithoutInitialAlerts(), isEmpty);
    final alert = local.alerts.forAccident(accident.id).single;
    expect(alert.kind, AlertKind.initial);
    expect(alert.status, AlertStatus.queued);
  });

  test('zero valid contacts blocks start with explicit error', () async {
    for (final c in local.contacts.all()) {
      await local.contacts.remove(c.id);
    }
    controller.refreshContacts();
    final started =
        await controller.startFromNative(_nativeCrash(timestamp: 7100));
    expect(started, isFalse);
    expect(controller.state.phase, EmergencyPhase.error);
    expect(controller.state.errorMessage, contains('No emergency contacts'));
    expect(local.accidents.all(), isEmpty);
  });

  test('duplicate canonical numbers are rejected/frozen-deduped', () async {
    // Repository should reject duplicate canonical number.
    final dup = await local.contacts.add('Mona Dup', '01234 567 890');
    expect(dup.isSuccess, isFalse);
    expect(local.contacts.activeOrdered().length, 1);

    // Frozen recipient dedupe prevents double alert creation for same incident.
    await controller.startFromNative(_nativeCrash(timestamp: 7200));
    await controller.confirmHelp();
    final alerts = local.alerts.forAccident(local.accidents.all().single.id);
    expect(alerts, hasLength(1));
    expect(alerts.single.phoneSnapshot, '+201234567890');
  });

  test('recipient set is frozen at incident start', () async {
    await controller.startFromNative(_nativeCrash(timestamp: 7300));
    // Add a new contact during countdown; should not affect current incident.
    final added = await local.contacts.add('New Contact', '01000000000');
    expect(added.isSuccess, isTrue);
    await controller.confirmHelp();
    final alerts = local.alerts.forAccident(local.accidents.all().single.id);
    expect(alerts.map((a) => a.phoneSnapshot), ['+201234567890']);
  });

  test('confirm and cancel racing do not corrupt state or duplicate alerts',
      () async {
    await controller.startFromNative(_nativeCrash(timestamp: 7400));
    final results = await Future.wait([
      controller.confirmHelp(),
      controller.cancel(),
    ]);
    expect(results, hasLength(2));
    expect(results.every((r) => r.outcome != EmergencyActionOutcome.failed),
        isTrue);
    expect(
      results.any((r) =>
          r.isCompleted ||
          r.isAlreadyCompleted ||
          r.outcome == EmergencyActionOutcome.tooLate),
      isTrue,
    );

    final a = local.accidents.all().single;
    expect(
      a.status,
      anyOf(AccidentStatus.alertTriggered, AccidentStatus.cancelled,
          AccidentStatus.resolved),
    );
    final initials = local.alerts
        .forAccident(a.id)
        .where((al) => al.kind == AlertKind.initial)
        .toList();
    expect(initials.length, lessThanOrEqualTo(1));
    final ids = initials.map((e) => e.id).toSet();
    expect(ids.length, initials.length);
  });

  test('repeated accident events while active are ignored', () async {
    expect(await controller.startFromNative(_nativeCrash(timestamp: 7500)),
        isTrue);
    expect(await controller.startFromNative(_nativeCrash(timestamp: 7501)),
        isFalse);
    expect(await controller.startFromNative(_nativeCrash(timestamp: 7502)),
        isFalse);
    expect(local.accidents.all(), hasLength(1));
  });

  test('duplicate send taps do not open multiple composers', () async {
    await controller.startFromNative(_nativeCrash(timestamp: 7600));
    await controller.confirmHelp();
    final alert = controller.pendingAlerts.single;
    final results = await Future.wait([
      controller.sendAlertViaSms(alert),
      controller.sendAlertViaSms(alert),
    ]);
    expect(sms.calls, hasLength(1));
    expect(results.any((r) => r.isCompleted), isTrue);
    expect(
      results.any((r) =>
          r.isAlreadyCompleted || r.outcome == EmergencyActionOutcome.conflict),
      isTrue,
    );
    final stored =
        local.alerts.forAccident(local.accidents.all().single.id).single;
    expect(stored.status, AlertStatus.composerOpened);
  });

  test('timeout vs confirmation resolves to a single triggered incident',
      () async {
    await local.settings.update((s) => s.copyWith(countdownSec: 1));
    expect(await controller.startFromNative(_nativeCrash(timestamp: 7700)),
        isTrue);
    final confirm = controller.confirmHelp();
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    final confirmResult = await confirm;
    expect(
        confirmResult.isCompleted || confirmResult.isAlreadyCompleted, isTrue);
    final a = local.accidents.all().single;
    expect(a.status, AccidentStatus.alertTriggered);
    expect(
        local.alerts
            .forAccident(a.id)
            .where((al) => al.kind == AlertKind.initial)
            .length,
        1);
    expect(
        controller.state.phase,
        anyOf(
            EmergencyPhase.helpConfirmed, EmergencyPhase.awaitingConfirmation));
  });

  test('dispose during countdown is safe and stops further transitions',
      () async {
    await local.settings.update((s) => s.copyWith(countdownSec: 2));
    expect(await controller.startFromNative(_nativeCrash(timestamp: 7800)),
        isTrue);
    await controller.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    // No crash and no late state callback after dispose; accident remains in countdown/detected (not double-triggered by timer).
    final a = local.accidents.all().single;
    expect(
      a.status,
      anyOf(AccidentStatus.countdown, AccidentStatus.detected,
          AccidentStatus.alertTriggered),
    );
    // If it was triggered by a race, there must still be only one accident/alert set.
    expect(local.accidents.all(), hasLength(1));
  });

  test('invalid transitions return explicit results', () async {
    final completeIdle = await controller.complete();
    expect(completeIdle.outcome, EmergencyActionOutcome.unavailable);
    final cancelIdle = await controller.cancel();
    expect(cancelIdle.outcome, EmergencyActionOutcome.unavailable);

    await controller.startFromNative(_nativeCrash(timestamp: 7900));
    await controller.cancel();
    final confirmAfterCancel = await controller.confirmHelp();
    expect(confirmAfterCancel.isCompleted, isFalse);
    expect(
      confirmAfterCancel.outcome,
      anyOf(
          EmergencyActionOutcome.tooLate,
          EmergencyActionOutcome.alreadyCompleted,
          EmergencyActionOutcome.unavailable),
    );
  });
}
