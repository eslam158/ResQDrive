import 'package:flutter/services.dart';

enum PhoneCallStatus { placed, failed, noPermission }

class PhoneCallResult {
  const PhoneCallResult(this.status, {this.code});
  final PhoneCallStatus status;
  final String? code;

  bool get isPlaced => status == PhoneCallStatus.placed;
}

/// Places a real call (ACTION_CALL / TelecomManager), not the dialer.
/// Needs the CALL_PHONE runtime permission.
abstract interface class PhoneCaller {
  Future<bool> hasPermission();
  Future<PhoneCallResult> call({required String number});
}

class NativePhoneCaller implements PhoneCaller {
  const NativePhoneCaller();

  static const MethodChannel _channel = MethodChannel('resqdrive/call');

  @override
  Future<bool> hasPermission() async {
    try {
      return (await _channel.invokeMethod<bool>('hasPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<PhoneCallResult> call({required String number}) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'call',
        <String, Object?>{'number': number},
      );
      final ok = raw?['ok'] == true;
      final code = raw?['code'] as String?;
      if (ok) return const PhoneCallResult(PhoneCallStatus.placed);
      if (code == 'NO_PERMISSION') {
        return const PhoneCallResult(PhoneCallStatus.noPermission,
            code: 'NO_PERMISSION');
      }
      return PhoneCallResult(PhoneCallStatus.failed, code: code ?? 'UNKNOWN');
    } catch (_) {
      return const PhoneCallResult(PhoneCallStatus.failed, code: 'CHANNEL_ERROR');
    }
  }
}
