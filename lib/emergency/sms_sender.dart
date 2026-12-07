import 'package:flutter/services.dart';

enum SmsSendStatus { sent, failed, noPermission }

class SmsSendResult {
  const SmsSendResult(this.status, {this.code});
  final SmsSendStatus status;
  final String? code;
}

/// Sends an SMS in the background (no composer). "sent" means the phone handed
/// every part to the carrier. It does not mean delivered.
abstract interface class SmsSender {
  Future<bool> hasPermission();
  Future<SmsSendResult> send({required String phone, required String body});
}

class NativeSmsSender implements SmsSender {
  const NativeSmsSender();

  static const MethodChannel _channel = MethodChannel('resqdrive/sms');

  @override
  Future<bool> hasPermission() async {
    try {
      return (await _channel.invokeMethod<bool>('hasPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<SmsSendResult> send({
    required String phone,
    required String body,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'send',
        <String, Object?>{'phone': phone, 'body': body},
      );
      final ok = raw?['ok'] == true;
      final code = raw?['code'] as String?;
      if (ok) return const SmsSendResult(SmsSendStatus.sent);
      if (code == 'NO_PERMISSION') {
        return const SmsSendResult(SmsSendStatus.noPermission, code: 'NO_PERMISSION');
      }
      return SmsSendResult(SmsSendStatus.failed, code: code ?? 'UNKNOWN');
    } catch (e) {
      return const SmsSendResult(SmsSendStatus.failed, code: 'CHANNEL_ERROR');
    }
  }
}
