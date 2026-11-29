import '../db/app_database.dart';
import 'accident_repository.dart';
import 'alert_repository.dart';
import 'contacts_repository.dart';
import 'settings_repository.dart';
import 'trip_repository.dart';

/// The only public entry point to local data (docs/04 §1).
///
/// It owns the Hive bootstrap and exposes repositories — never a `Box` and
/// never [AppDatabase]. UI, emergency, sync and native-ingest code must go
/// through this object.
///
/// ```dart
/// final local = await LocalData.open();
/// final contacts = local.contacts.activeOrdered(); // synchronous
/// final settings = local.settings.current;         // synchronous
/// ```
class LocalData {
  LocalData._(
    this._db, {
    required this.settings,
    required this.contacts,
    required this.trips,
    required this.accidents,
    required this.alerts,
  });

  final AppDatabase _db;

  final SettingsRepository settings;
  final ContactsRepository contacts;
  final TripRepository trips;
  final AccidentRepository accidents;
  final AlertRepository alerts;

  /// Opens the critical boxes (and, by default, trips) and makes sure the
  /// singleton settings record exists.
  ///
  /// Pass `openDeferred: false` when the app wants to reach the first frame
  /// first; then call [openDeferredBoxes] before using [trips]. Trips and the
  /// log box are optional for starting (docs/01 §13).
  static Future<LocalData> open({
    String? directory,
    bool openDeferred = true,
  }) async {
    final db = await AppDatabase.init(
      directory: directory,
      openDeferred: openDeferred,
    );
    final local = LocalData._(
      db,
      settings: SettingsRepository(db),
      contacts: ContactsRepository(db),
      trips: TripRepository(db),
      accidents: AccidentRepository(db),
      alerts: AlertRepository(db),
    );
    await local.settings.ensureDefaults();
    return local;
  }

  /// Opens the trips and lazy-log boxes after the first frame.
  Future<void> openDeferredBoxes() => _db.openDeferredBoxes();

  /// Flushes every open box to disk.
  Future<void> flush() => _db.flush();

  /// Marks a clean shutdown and closes every box. Safe to call twice.
  Future<void> close({bool clean = true}) => _db.close(clean: clean);

  /// Clears all local user data (sign-out / account switch).
  Future<void> clearAllData() => _db.clearAllData();

  /// Boxes that had to be quarantined/rebuilt during this start. Names only,
  /// so no Hive type leaks into the UI layer.
  List<String> get recoveredBoxNames =>
      List<String>.unmodifiable(_db.recoveredBoxes.map((r) => r.boxName));

  bool get hadRecovery => _db.recoveredBoxes.isNotEmpty;
}
