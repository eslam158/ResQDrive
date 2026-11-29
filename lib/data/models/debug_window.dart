import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';

part 'debug_window.g.dart';

/// Optional raw sensor window captured around an accident (typeId 7).
///
/// Disabled by default. Stored in a LazyBox, last 20 / 7 days. Never synced.
/// No continuous sensor stream is ever persisted.
@HiveType(typeId: 7)
class DebugWindow {
  DebugWindow({
    required this.accidentId,
    required this.capturedAt,
    required this.sampleRateHz,
    required this.channels,
    required this.data,
  });

  @HiveField(0)
  final String accidentId;

  @HiveField(1)
  final int capturedAt;

  @HiveField(2)
  final int sampleRateHz;

  @HiveField(3)
  final List<String> channels;

  @HiveField(4)
  final Uint8List data;
}

