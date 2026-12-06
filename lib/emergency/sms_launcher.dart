import 'package:url_launcher/url_launcher.dart';

/// Opens the phone's SMS composer. Sending itself always stays a conscious user
/// action (Android has no permission-free way to send silently).
abstract interface class SmsLauncher {
  Future<bool> openComposer({required String phone, required String body});
}

class UrlLauncherSmsLauncher implements SmsLauncher {
  const UrlLauncherSmsLauncher();

  @override
  Future<bool> openComposer({required String phone, required String body}) async {
    final uri = Uri.parse(
      'sms:${Uri.encodeComponent(phone)}?body=${Uri.encodeComponent(body)}',
    );
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
