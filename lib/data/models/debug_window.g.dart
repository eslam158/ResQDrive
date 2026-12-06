// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'debug_window.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class DebugWindowAdapter extends TypeAdapter<DebugWindow> {
  @override
  final typeId = 7;

  @override
  DebugWindow read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return DebugWindow(
      accidentId: fields[0] as String,
      capturedAt: (fields[1] as num).toInt(),
      sampleRateHz: (fields[2] as num).toInt(),
      channels: (fields[3] as List).cast<String>(),
      data: fields[4] as Uint8List,
    );
  }

  @override
  void write(BinaryWriter writer, DebugWindow obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.accidentId)
      ..writeByte(1)
      ..write(obj.capturedAt)
      ..writeByte(2)
      ..write(obj.sampleRateHz)
      ..writeByte(3)
      ..write(obj.channels)
      ..writeByte(4)
      ..write(obj.data);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DebugWindowAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
