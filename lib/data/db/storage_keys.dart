/// The singleton settings record always uses this key (docs/03).
class SettingsKeys {
  SettingsKeys._();

  static const String singleton = 'app_settings';
}

/// File names shared with the native side (docs/04 §6–7).
class NativeFiles {
  NativeFiles._();

  static const String emergencySnapshot = 'emergency_snapshot.json';
  static const String nativeOutbox = 'native_outbox.jsonl';
}
