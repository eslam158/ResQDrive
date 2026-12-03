import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/db/box_names.dart';

/// Opens [LocalData] with every critical box backed by Hive's in-memory
/// backend.
///
/// Widget tests run inside a fake-async zone, so real file I/O from the default
/// Hive backend never completes. Pre-opening the boxes with `bytes:` makes the
/// repositories finish their writes in microtasks, which `pump()` flushes.
Future<LocalData> openMemoryLocalData(String directory) async {
  Hive.init(directory);
  AppDatabase.registerAdapters();

  await Future.wait([
    Hive.openBox<AppSettings>(
      BoxNames.settings,
      bytes: Uint8List(0),
    ),
    Hive.openBox<EmergencyContact>(
      BoxNames.contacts,
      bytes: Uint8List(0),
    ),
    Hive.openBox<Accident>(
      BoxNames.accidents,
      bytes: Uint8List(0),
    ),
    Hive.openBox<EmergencyAlert>(
      BoxNames.alerts,
      bytes: Uint8List(0),
    ),
    Hive.openBox<dynamic>(
      BoxNames.meta,
      bytes: Uint8List(0),
    ),
    Hive.openBox<Trip>(
      BoxNames.trips,
      bytes: Uint8List(0),
    ),
  ]);

  return LocalData.open(directory: directory);
}
