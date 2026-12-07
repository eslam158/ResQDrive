import 'package:flutter_test/flutter_test.dart';
import 'package:risk_drive/emergency/emergency_call_launcher.dart';

class _FakeCallLauncher implements EmergencyCallLauncher {
  String? lastNumber;
  bool result = true;
  @override
  Future<bool> openDialer({required String number}) async {
    lastNumber = number;
    return result;
  }
}

void main() {
  test('fake launcher records number and returns result', () async {
    final fake = _FakeCallLauncher()..result = true;
    final ok = await fake.openDialer(number: '123');
    expect(ok, isTrue);
    expect(fake.lastNumber, '123');
  });

  test('real url launcher rejects empty number', () async {
    const launcher = UrlLauncherEmergencyCallLauncher();
    expect(await launcher.openDialer(number: '   '), isFalse);
  });
}
