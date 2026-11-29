// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'emergency_alert.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class EmergencyAlertAdapter extends TypeAdapter<EmergencyAlert> {
  @override
  final typeId = 5;

  @override
  EmergencyAlert read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return EmergencyAlert(
      id: fields[0] as String,
      accidentId: fields[1] as String,
      contactId: fields[2] as String,
      contactNameSnapshot: fields[3] as String,
      phoneSnapshot: fields[4] as String,
      channel: fields[5] as AlertChannel,
      kind: fields[6] as AlertKind,
      message: fields[7] as String,
      status: fields[8] as AlertStatus,
      retryCount: fields[9] == null ? 0 : (fields[9] as num).toInt(),
      nextRetryAt: (fields[10] as num?)?.toInt(),
      createdAt: (fields[11] as num?)?.toInt(),
      lastAttemptAt: (fields[12] as num?)?.toInt(),
      sentAt: (fields[13] as num?)?.toInt(),
      deliveredAt: (fields[14] as num?)?.toInt(),
      errorCode: fields[15] as String?,
      errorMessage: fields[16] as String?,
      updatedAt: (fields[17] as num?)?.toInt(),
      deletedAt: (fields[18] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, EmergencyAlert obj) {
    writer
      ..writeByte(19)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.accidentId)
      ..writeByte(2)
      ..write(obj.contactId)
      ..writeByte(3)
      ..write(obj.contactNameSnapshot)
      ..writeByte(4)
      ..write(obj.phoneSnapshot)
      ..writeByte(5)
      ..write(obj.channel)
      ..writeByte(6)
      ..write(obj.kind)
      ..writeByte(7)
      ..write(obj.message)
      ..writeByte(8)
      ..write(obj.status)
      ..writeByte(9)
      ..write(obj.retryCount)
      ..writeByte(10)
      ..write(obj.nextRetryAt)
      ..writeByte(11)
      ..write(obj.createdAt)
      ..writeByte(12)
      ..write(obj.lastAttemptAt)
      ..writeByte(13)
      ..write(obj.sentAt)
      ..writeByte(14)
      ..write(obj.deliveredAt)
      ..writeByte(15)
      ..write(obj.errorCode)
      ..writeByte(16)
      ..write(obj.errorMessage)
      ..writeByte(17)
      ..write(obj.updatedAt)
      ..writeByte(18)
      ..write(obj.deletedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmergencyAlertAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
