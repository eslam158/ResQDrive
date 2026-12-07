import 'package:flutter_test/flutter_test.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/sms_sender.dart';

// NOTE for Karim: this only covers the SmsSender contract. Wire a full
// controller test next to the existing ones in test/features/
// emergency_controller_test.dart using FakeSmsSender below.
class FakeSmsSender implements SmsSender {
  FakeSmsSender({this.permitted = true, this.status = SmsSendStatus.sent});
  bool permitted;
  SmsSendStatus status;
  final List<({String phone, String body})> calls = [];

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<SmsSendResult> send({required String phone, required String body}) async {
    calls.add((phone: phone, body: body));
    return SmsSendResult(status);
  }
}

void main() {
  test('fake sender records calls', () async {
    final s = FakeSmsSender();
    final r = await s.send(phone: '+201000000000', body: 'x');
    expect(r.status, SmsSendStatus.sent);
    expect(s.calls.length, 1);
    expect(AlertStatus.sentToCarrier.code, 3);
  });
}
