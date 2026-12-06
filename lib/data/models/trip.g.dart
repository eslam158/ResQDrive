// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trip.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class TripAdapter extends TypeAdapter<Trip> {
  @override
  final typeId = 3;

  @override
  Trip read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Trip(
      id: fields[0] as String,
      startedAt: (fields[1] as num).toInt(),
      endedAt: (fields[2] as num?)?.toInt(),
      startLat: (fields[3] as num?)?.toDouble(),
      startLng: (fields[4] as num?)?.toDouble(),
      endLat: (fields[5] as num?)?.toDouble(),
      endLng: (fields[6] as num?)?.toDouble(),
      lastLat: (fields[7] as num?)?.toDouble(),
      lastLng: (fields[8] as num?)?.toDouble(),
      lastCheckpointAt: (fields[9] as num?)?.toInt(),
      distanceM: fields[10] == null ? 0 : (fields[10] as num).toDouble(),
      maxSpeedMps: fields[11] == null ? 0 : (fields[11] as num).toDouble(),
      accidentCount: fields[12] == null ? 0 : (fields[12] as num).toInt(),
      status: fields[13] == null ? TripStatus.active : fields[13] as TripStatus,
      updatedAt: (fields[14] as num?)?.toInt(),
      deletedAt: (fields[15] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, Trip obj) {
    writer
      ..writeByte(16)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.startedAt)
      ..writeByte(2)
      ..write(obj.endedAt)
      ..writeByte(3)
      ..write(obj.startLat)
      ..writeByte(4)
      ..write(obj.startLng)
      ..writeByte(5)
      ..write(obj.endLat)
      ..writeByte(6)
      ..write(obj.endLng)
      ..writeByte(7)
      ..write(obj.lastLat)
      ..writeByte(8)
      ..write(obj.lastLng)
      ..writeByte(9)
      ..write(obj.lastCheckpointAt)
      ..writeByte(10)
      ..write(obj.distanceM)
      ..writeByte(11)
      ..write(obj.maxSpeedMps)
      ..writeByte(12)
      ..write(obj.accidentCount)
      ..writeByte(13)
      ..write(obj.status)
      ..writeByte(14)
      ..write(obj.updatedAt)
      ..writeByte(15)
      ..write(obj.deletedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TripAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
