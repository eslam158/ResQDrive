/// Public local-data API.
///
/// Repositories and models are public; `AppDatabase` and its box getters are
/// deliberately **not** exported (docs/04 §1). Import this file, not
/// `data/db/...`.
library;

export 'enums/enums.dart';
export 'models/models.dart';
export 'repositories/accident_repository.dart';
export 'repositories/alert_repository.dart';
export 'repositories/contacts_repository.dart';
export 'repositories/contracts.dart';
export 'repositories/local_data.dart';
export 'repositories/settings_repository.dart';
export 'repositories/trip_repository.dart';
export 'util/result.dart';
