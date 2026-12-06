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

    expect(local.accidents.all().single.detectionSource,
        DetectionSource.unknown);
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

  test('manual sending hands the alert to the composer and records it',
      () async {
    await controller.startFromNative(_nativeCrash(timestamp: 5000));
    await controller.confirmHelp();

    expect(controller.state.phase, EmergencyPhase.helpConfirmed);
    final accident = local.accidents.all().single;
    expect(accident.status, AccidentStatus.alertTriggered);

    final pending = controller.pendingAlerts;
    expect(pending, hasLength(1));
    expect(await controller.sendAlertViaSms(pending.single), isTrue);

    expect(sms.calls, hasLength(1));
    expect(sms.calls.single.phone, '+201234567890');
    expect(sms.calls.single.body, contains('ResQDrive'));
    expect(local.alerts.forAccident(accident.id).single.status,
        AlertStatus.sentToCarrier);
    expect(controller.pendingAlerts, isEmpty);
  });

  test('a composer failure marks the alert as failed', () async {
    sms.result = false;
    await controller.startFromNative(_nativeCrash(timestamp: 7000));
    await controller.confirmHelp();

    final alert = controller.pendingAlerts.single;
    expect(await controller.sendAlertViaSms(alert), isFalse);

    final stored =
        local.alerts.forAccident(local.accidents.all().single.id).single;
    expect(stored.status, AlertStatus.failed);
    expect(stored.errorCode, 'SMS_COMPOSER_NOT_OPENED');
  });

  test('cancelling after sending resolves and queues a cancellation update',
      () async {
    await controller.startFromNative(_nativeCrash(timestamp: 6000));
    await controller.confirmHelp();
    await controller.sendAlertViaSms(controller.pendingAlerts.single);

    final id = local.accidents.all().single.id;
    await controller.cancel();

    expect(
      controller.state.phase,
      EmergencyPhase.cancelled,
      reason: controller.state.errorMessage,
    );
    expect(local.accidents.byId(id)!.status, AccidentStatus.resolved);

    final alerts = local.alerts.forAccident(id);
    expect(alerts, hasLength(2));
    expect(
      alerts.where((alert) => alert.kind == AlertKind.initial).single.status,
      AlertStatus.sentToCarrier,
    );
    expect(
      alerts.where((alert) => alert.kind == AlertKind.cancellation).single.status,
      AlertStatus.queued,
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
}
