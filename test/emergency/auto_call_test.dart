import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/emergency_controller.dart';
import 'package:risk_drive/emergency/phone_caller.dart';
import 'package:risk_drive/emergency/sms_sender.dart';

import '../features/memory_local_data.dart';

class _FakePhoneCaller implements PhoneCaller {
  bool permitted = true;
  PhoneCallStatus status = PhoneCallStatus.placed;
  String? code;
  final List<String> calls = <String>[];

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<PhoneCallResult> call({required String number}) async {
    calls.add(number);
    return PhoneCallResult(status, code: code);
  }
}

class _FakeSmsSender implements SmsSender {
  bool permitted = true;
  final List<String> phones = <String>[];

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<SmsSendResult> send({
    required String phone,
    required String body,
  }) async {
    phones.add(phone);
    return const SmsSendResult(SmsSendStatus.sent);
  }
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

/// The countdown is clamped to 5 s, so expiry tests wait it out.
Future<void> _waitForCountdown() =>
    Future<void>.delayed(const Duration(milliseconds: 6500));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late LocalData local;
  late _FakePhoneCaller caller;
  late _FakeSmsSender sender;
  late EmergencyController controller;

  setUp(() async {
    await Hive.close();
    tempDir = await Directory.systemTemp.createTemp('resqdrive_autocall_');
    local = await openMemoryLocalData(tempDir.path);
    await local.settings.update(
      (settings) => settings.copyWith(
        countdownSec: 5,
        alertPolicy: AlertPolicy.countdownAlways,
        autoCallEmergency: true,
      ),
    );
    final contact = await local.contacts.add('Mona', '01234567890');
    expect(contact.isSuccess, isTrue, reason: contact.error?.toString());

    caller = _FakePhoneCaller();
    sender = _FakeSmsSender();
    controller = EmergencyController(
      localData: local,
      smsSender: sender,
      phoneCaller: caller,
    );
  });

  tearDown(() async {
    await controller.dispose();
    await Hive.close();
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {
      // Best effort.
    }
  });

  test('cancelling before the countdown ends never places the call', () async {
    await controller.startFromNative(_nativeCrash(timestamp: 100));
    expect(controller.state.phase, EmergencyPhase.countdown);

    await controller.cancel();
    await _waitForCountdown();

    expect(caller.calls, isEmpty);
    expect(sender.phones, isEmpty);
    expect(controller.state.phase, EmergencyPhase.cancelled);
  });

  test('countdown expiry places one call to 123 after the SMS', () async {
    await controller.startFromNative(_nativeCrash(timestamp: 200));
    await _waitForCountdown();

    expect(caller.calls, ['123']);
    expect(sender.phones, hasLength(1));
  });

  test('a missing CALL_PHONE permission keeps the SMS flow intact', () async {
    caller.permitted = false;

    await controller.startFromNative(_nativeCrash(timestamp: 300));
    await _waitForCountdown();

    expect(caller.calls, isEmpty);
    expect(sender.phones, hasLength(1));
    expect(controller.state.note, contains('Emergency call not placed'));
  });

  test('the switch off means SMS only', () async {
    await local.settings.update(
      (settings) => settings.copyWith(autoCallEmergency: false),
    );

    await controller.startFromNative(_nativeCrash(timestamp: 400));
    await _waitForCountdown();

    expect(caller.calls, isEmpty);
    expect(sender.phones, hasLength(1));
  });

  test('the simulated test flow never dials', () async {
    await controller.startTest();
    await _waitForCountdown();

    expect(caller.calls, isEmpty);
  });
}
