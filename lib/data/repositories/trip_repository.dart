import 'dart:async';
import 'dart:math' as math;

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../enums/enums.dart';
import '../models/trip.dart';
import '../util/time.dart';
import 'contracts.dart';

/// Owns trips (docs/04 §1).
///
/// Checkpoints are incremental: `distanceM` is the distance since the previous
/// checkpoint and is added to the trip total. `maxSpeedMps` keeps the maximum
/// seen value.
class TripRepository {
  TripRepository(this._db) : _queue = SerialQueue();

  final AppDatabase _db;
  final SerialQueue _queue;

  Box<Trip> get _box => _db.tripsBox;

  /// Starts a new trip and records it as the active trip in Meta.
  Future<Trip> start({double? lat, double? lng}) {
    return _queue.run(() async {
      final now = nowMs();
      final trip = Trip(
        id: _db.ids.v7(),
        startedAt: now,
        startLat: lat,
        startLng: lng,
        lastLat: lat,
        lastLng: lng,
        lastCheckpointAt: now,
        status: TripStatus.active,
        updatedAt: now,
      );
      await _box.put(trip.id, trip);
      await _db.meta.setActiveTripId(trip.id);
      return trip;
    });
  }

  /// Writes a checkpoint. [distanceM] is the distance since the last
  /// checkpoint, not the lifetime total.
  Future<void> checkpoint(
    String id, {
    double? lat,
    double? lng,
    double? distanceM,
    double? maxSpeedMps,
  }) {
    return _queue.run(() async {
      final trip = _requireTrip(id);
      final now = nowMs();
      await _box.put(
        id,
        trip.copyWith(
          lastLat: lat ?? trip.lastLat,
          lastLng: lng ?? trip.lastLng,
          lastCheckpointAt: now,
          distanceM: trip.distanceM + (distanceM ?? 0),
          maxSpeedMps: math.max(trip.maxSpeedMps, maxSpeedMps ?? 0),
          updatedAt: now,
        ),
      );
    });
  }

  /// Ends a trip. An interrupted trip stays interrupted.
  Future<void> end(String id, {double? lat, double? lng}) {
    return _queue.run(() async {
      final trip = _requireTrip(id);
      final now = nowMs();
      final status = trip.status == TripStatus.interrupted
          ? TripStatus.interrupted
          : TripStatus.completed;
      await _box.put(
        id,
        trip.copyWith(
          endedAt: now,
          endLat: lat ?? trip.lastLat,
          endLng: lng ?? trip.lastLng,
          lastCheckpointAt: now,
          status: status,
          updatedAt: now,
        ),
      );
      if (_db.meta.activeTripId == id) {
        await _db.meta.setActiveTripId(null);
      }
    });
  }

  /// A non-deleted trip, or `null`.
  Trip? byId(String id) {
    final trip = _box.get(id);
    if (trip == null || trip.isDeleted) return null;
    return trip;
  }

  /// All non-deleted trips, newest first.
  List<Trip> all() {
    final trips = _box.values.where((t) => !t.isDeleted).toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return List<Trip>.unmodifiable(trips);
  }

  /// Emits the current list immediately, then after every write.
  Stream<List<Trip>> watchRecent({int limit = 50}) async* {
    yield _recent(limit);
    await for (final _ in _box.watch()) {
      yield _recent(limit);
    }
  }

  /// Cheap counts for the History screen. Synchronous and in-memory.
  HistorySummary summary() {
    final trips = all();
    final accidentCount = _db.accidentsBox.values
        .where((a) => !a.isDeleted && a.isCrashLike)
        .length;
    return HistorySummary(
      tripCount: trips.length,
      accidentCount: accidentCount,
      lastTrip: trips.isEmpty ? null : trips.first,
    );
  }

  List<Trip> _recent(int limit) {
    if (limit <= 0) return const <Trip>[];
    final trips = all();
    return List<Trip>.unmodifiable(
      trips.length <= limit ? trips : trips.sublist(0, limit),
    );
  }

  Trip _requireTrip(String id) {
    final trip = _box.get(id);
    if (trip == null || trip.isDeleted) {
      throw StateError('Trip not found: $id');
    }
    return trip;
  }
}
