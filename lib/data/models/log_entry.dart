import 'package:hive_ce/hive_ce.dart';

import '../enums/enums.dart';
import '../util/time.dart';

part 'log_entry.g.dart';

/// A diagnostic log line (typeId 6, stored in a LazyBox).
///
/// Logs are a device-only ring buffer (500 entries / 14 days) and are never
/// synced. Never log phone numbers, coordinates or tokens.
@HiveType(typeId: 6)
class LogEntry {
  LogEntry({
    required this.id,
    int? at,
    this.level = LogLevel.info,
    required this.tag,
    required this.message,
    this.accidentId,
  }) : at = at ?? nowMs();

  @HiveField(0)
  final String id;

  @HiveField(1)
  final int at;

  @HiveField(2)
  final LogLevel level;

  @HiveField(3)
  final String tag;

  @HiveField(4)
  final String message;

  @HiveField(5)
  final String? accidentId;
}

