import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/emergency_controller.dart';
import 'package:risk_drive/emergency/emergency_message_builder.dart';
import 'package:risk_drive/emergency/location_service.dart';
import 'package:risk_drive/emergency/sms_launcher.dart';
import 'package:risk_drive/emergency/sms_sender.dart';

import '../features/memory_local_data.dart';

/// Records every automatic send and reports the outcome the test asks for.
class _FakeSmsSender implements SmsSender {
  bool permitted = true;
  SmsSendStatus status = SmsSendStatus.sent;
  String? code;
  final List<({String phone, String body})> calls =
      <({String phone, String body})>[];

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<SmsSendResult> send({
    required String phone,
    required String body,
  }) async {
    calls.add((phone: phone, body: body));
    return SmsSendResult(status, code: code);
  }
}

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

/// No location in these tests: the incident coordinates come from the crash
/// event itself, which is what a real crash reports.
class _NoLocationSource implements LocationDataSource {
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

Map<String, dynamic> _nativeCrash({required int timestamp}) =>
    <String, dynamic>{
      'type': 'crash',
      'source': 'model',
      'timestamp': timestamp,
      'crashProbability': 0.95,
      'lat': 30.0444,
      'lon': 31.2357,
      'accuracyM': 5.0,
      'speedKmh': 60.0,
    };

Accident _accident({double? lat, double? lng}) => Accident(
      id: 'acc-1',
      referenceCode: 'RQ-1',
      detectedAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
      eventClass: EventClass.crash,
      confidence: 0.9,
      severity: Severity.severe,
      detectionSource: DetectionSource.aiCnn,
      status: AccidentStatus.alertTriggered,
      triggerReason: TriggerReason.immediatePolicy,
      alertSummary: AlertSummary.pending,
      updatedAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
      lat: lat,
      lng: lng,
      locationAccuracyM: lat == null ? null : 12,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('message text works with no internet', () {
    test('coordinates are written out next to the map link', () {
      const builder = EmergencyMessageBuilder(languageCode: 'en');
      final message =
          builder.build(
        accident: _accident(lat: 30.0444, lng: 31.2357),
        contacts: const [],
      );

      expect(message, contains('Location: 30.044400, 31.235700'));
      expect(message, contains('https://maps.google.com/?q=30.044400,31.235700'));
    });

    test('missing location stays explicit and has no link', () {
      const builder = EmergencyMessageBuilder(languageCode: 'en');
      final message = builder.build(accident: _accident(), contacts: const []);

      expect(message, contains('Location: unavailable'));
      expect(message, isNot(contains('maps.google.com')));
    });
  });

  group('automatic SMS', () {
    late Directory tempDir;
    late LocalData local;
    late _FakeSmsSender sender;
    late _FakeSmsLauncher composer;
    late EmergencyController controller;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_autosms_');
      local = await openMemoryLocalData(tempDir.path);
      await local.settings.update(
        (settings) => settings.copyWith(
          alertPolicy: AlertPolicy.immediateOnHighConfidence,
          immediateAlertThreshold: 0.90,
        ),
      );
      final contact = await local.contacts.add('Mona', '01234567890');
      expect(contact.isSuccess, isTrue, reason: contact.error?.toString());

      sender = _FakeSmsSender();
      composer = _FakeSmsLauncher();
      controller = EmergencyController(
        localData: local,
        smsSender: sender,
        smsLauncher: composer,
        locationService: LocationService(dataSource: _NoLocationSource()),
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

    test('sends without the composer and records sentToCarrier', () async {
      await controller.startFromNative(_nativeCrash(timestamp: 100));

      expect(sender.calls, hasLength(1));
      expect(sender.calls.single.phone, '+201234567890');
      expect(sender.calls.single.body, contains('ResQDrive'));
      // Language follows the settings; the coordinates must be in the text
      // either way so the message is usable with no data.
      expect(sender.calls.single.body, contains('30.044400, 31.235700'));
      expect(composer.calls, isEmpty);

      final accident = local.accidents.all().single;
      expect(
        local.alerts.forAccident(accident.id).single.status,
        AlertStatus.sentToCarrier,
      );
    });

    test('without SEND_SMS nothing is sent and the alerts stay queued',
        () async {
      sender.permitted = false;

      await controller.startFromNative(_nativeCrash(timestamp: 200));

      expect(sender.calls, isEmpty);
      expect(composer.calls, isEmpty);
      final accident = local.accidents.all().single;
      expect(
        local.alerts.forAccident(accident.id).single.status,
        AlertStatus.queued,
      );
      expect(controller.state.note, contains('Send SMS'));
      expect(controller.pendingAlerts, hasLength(1));
    });

    test('a rejected send falls back to the composer once', () async {
      sender.status = SmsSendStatus.failed;
      sender.code = 'RESULT_1';

      await controller.startFromNative(_nativeCrash(timestamp: 300));

      expect(sender.calls, hasLength(1));
      expect(composer.calls, hasLength(1));
      expect(composer.calls.single.phone, '+201234567890');
      expect(composer.calls.single.body, contains('ResQDrive'));

      final accident = local.accidents.all().single;
      expect(
        local.alerts.forAccident(accident.id).single.status,
        AlertStatus.composerOpened,
      );
    });

    test('a timeout is not treated as a rejection', () async {
      sender.status = SmsSendStatus.failed;
      sender.code = 'TIMEOUT';

      await controller.startFromNative(_nativeCrash(timestamp: 400));

      expect(composer.calls, isEmpty);
      final accident = local.accidents.all().single;
      expect(
        local.alerts.forAccident(accident.id).single.status,
        AlertStatus.failed,
      );
      expect(controller.state.note, contains('Use the SMS buttons'));
    });

    test('test SMS button reports a missing permission instead of sending',
        () async {
      sender.permitted = false;

      final result = await controller.sendTestSms();

      expect(result.outcome, EmergencyActionOutcome.failed);
      expect(result.message, contains('Send SMS'));
      expect(sender.calls, isEmpty);
    });

    test('test SMS button sends one real message to the first contact',
        () async {
      final result = await controller.sendTestSms();

      expect(result.outcome, EmergencyActionOutcome.completed);
      expect(sender.calls, hasLength(1));
      expect(sender.calls.single.phone, '+201234567890');
      expect(sender.calls.single.body, contains('ResQDrive'));
    });
  });
}
