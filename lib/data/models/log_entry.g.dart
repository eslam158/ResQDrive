// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'log_entry.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class LogEntryAdapter extends TypeAdapter<LogEntry> {
  @override
  final typeId = 6;

  @override
  LogEntry read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return LogEntry(
      id: fields[0] as String,
      at: (fields[1] as num?)?.toInt(),
      level: fields[2] == null ? LogLevel.info : fields[2] as LogLevel,
      tag: fields[3] as String,
      message: fields[4] as String,
      accidentId: fields[5] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, LogEntry obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.at)
      ..writeByte(2)
      ..write(obj.level)
      ..writeByte(3)
      ..write(obj.tag)
      ..writeByte(4)
      ..write(obj.message)
      ..writeByte(5)
      ..write(obj.accidentId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogEntryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
