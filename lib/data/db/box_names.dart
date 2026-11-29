/// Hive box names. Kept in one place so nothing hard-codes a string.
class BoxNames {
  BoxNames._();

  static const String settings = 'settingsBox';
  static const String contacts = 'contactsBox';
  static const String trips = 'tripsBox';
  static const String accidents = 'accidentsBox';
  static const String alerts = 'alertsBox';
  static const String meta = 'metaBox';
  static const String log = 'logBox';
  static const String debugWindows = 'debugWindowsBox';

  /// Critical boxes are opened before `runApp` (docs/01 §13).
  static const List<String> critical = [
    settings,
    contacts,
    accidents,
    alerts,
    meta,
  ];

  /// Deferred boxes are opened after the first frame.
  static const List<String> deferred = [trips, log];
}
