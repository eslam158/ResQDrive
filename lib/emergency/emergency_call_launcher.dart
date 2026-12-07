import 'package:url_launcher/url_launcher.dart';

/// Opens the device dialer for an emergency number.
///
/// This uses `tel:` and only reports whether the dialer/handler was launched.
/// It does NOT place or complete a call automatically.
abstract interface class EmergencyCallLauncher {
  Future<bool> openDialer({required String number});
}

class UrlLauncherEmergencyCallLauncher implements EmergencyCallLauncher {
  const UrlLauncherEmergencyCallLauncher();

  @override
  Future<bool> openDialer({required String number}) async {
    final sanitized = number.trim();
    if (sanitized.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: sanitized);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
