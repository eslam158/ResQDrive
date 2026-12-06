import 'package:hive_ce/hive_ce.dart';

import '../enums/enums.dart';
import '../util/time.dart';

part 'trip.g.dart';

const Object _unset = Object();

/// A drive/trip (typeId 3, key = UUIDv7).
///
/// Checkpoints are written every ~30 s or ~100 m, never per GPS fix.
@HiveType(typeId: 3)
class Trip {
  Trip({
    required this.id,
    required this.startedAt,
    this.endedAt,
    this.startLat,
    this.startLng,
    this.endLat,
    this.endLng,
    this.lastLat,
    this.lastLng,
    this.lastCheckpointAt,
    this.distanceM = 0,
    this.maxSpeedMps = 0,
    this.accidentCount = 0,
    this.status = TripStatus.active,
    int? updatedAt,
    this.deletedAt,
  }) : updatedAt = updatedAt ?? nowMs();

  @HiveField(0)
  final String id;

  @HiveField(1)
  final int startedAt;

  @HiveField(2)
  final int? endedAt;

  @HiveField(3)
  final double? startLat;

  @HiveField(4)
  final double? startLng;

  @HiveField(5)
  final double? endLat;

  @HiveField(6)
  final double? endLng;

  @HiveField(7)
  final double? lastLat;

  @HiveField(8)
  final double? lastLng;

  @HiveField(9)
  final int? lastCheckpointAt;

  /// Meters (SI).
  @HiveField(10)
  final double distanceM;

  /// Meters per second (SI). UI converts to km/h.
  @HiveField(11)
  final double maxSpeedMps;

  /// Denormalized count of crash/SOS accidents on this trip.
  @HiveField(12)
  final int accidentCount;

  @HiveField(13)
  final TripStatus status;

  /// Sync field. Set by the repository on every write.
  @HiveField(14)
  final int updatedAt;

  /// Tombstone.
  @HiveField(15)
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  Trip copyWith({
    String? id,
    int? startedAt,
    Object? endedAt = _unset,
    Object? startLat = _unset,
    Object? startLng = _unset,
    Object? endLat = _unset,
    Object? endLng = _unset,
    Object? lastLat = _unset,
    Object? lastLng = _unset,
    Object? lastCheckpointAt = _unset,
    double? distanceM,
    double? maxSpeedMps,
    int? accidentCount,
    TripStatus? status,
    int? updatedAt,
    Object? deletedAt = _unset,
  }) =>
      Trip(
        id: id ?? this.id,
        startedAt: startedAt ?? this.startedAt,
        endedAt: identical(endedAt, _unset) ? this.endedAt : endedAt as int?,
        startLat: identical(startLat, _unset)
            ? this.startLat
            : startLat as double?,
        startLng: identical(startLng, _unset)
            ? this.startLng
            : startLng as double?,
        endLat: identical(endLat, _unset) ? this.endLat : endLat as double?,
        endLng: identical(endLng, _unset) ? this.endLng : endLng as double?,
        lastLat: identical(lastLat, _unset) ? this.lastLat : lastLat as double?,
        lastLng: identical(lastLng, _unset) ? this.lastLng : lastLng as double?,
        lastCheckpointAt: identical(lastCheckpointAt, _unset)
            ? this.lastCheckpointAt
            : lastCheckpointAt as int?,
        distanceM: distanceM ?? this.distanceM,
        maxSpeedMps: maxSpeedMps ?? this.maxSpeedMps,
        accidentCount: accidentCount ?? this.accidentCount,
        status: status ?? this.status,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt:
            identical(deletedAt, _unset) ? this.deletedAt : deletedAt as int?,
      );
}

