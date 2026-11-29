// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'accident.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class AccidentAdapter extends TypeAdapter<Accident> {
  @override
  final typeId = 4;

  @override
  Accident read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Accident(
      id: fields[0] as String,
      tripId: fields[1] as String?,
      detectedAt: (fields[2] as num).toInt(),
      eventClass: fields[3] as EventClass,
      confidence: (fields[4] as num).toDouble(),
      severity: fields[5] == null ? Severity.unknown : fields[5] as Severity,
      modelName: fields[6] as String?,
      modelVersion: fields[7] as String?,
      detectionSource: fields[8] as DetectionSource,
      peakAccelG: (fields[9] as num?)?.toDouble(),
      lat: (fields[10] as num?)?.toDouble(),
      lng: (fields[11] as num?)?.toDouble(),
      locationAccuracyM: (fields[12] as num?)?.toDouble(),
      locationTimestamp: (fields[13] as num?)?.toInt(),
      locationSource: fields[14] == null
          ? LocationSource.none
          : fields[14] as LocationSource,
      speedMps: (fields[15] as num?)?.toDouble(),
      status: fields[16] as AccidentStatus,
      triggerReason:
          fields[17] == null ? TriggerReason.none : fields[17] as TriggerReason,
      countdownSec: (fields[18] as num?)?.toInt(),
      countdownStartedAt: (fields[19] as num?)?.toInt(),
      cancelledAt: (fields[20] as num?)?.toInt(),
      alertTriggeredAt: (fields[21] as num?)?.toInt(),
      resolvedAt: (fields[22] as num?)?.toInt(),
      alertSummary:
          fields[23] == null ? AlertSummary.none : fields[23] as AlertSummary,
      repeatCount: fields[24] == null ? 0 : (fields[24] as num).toInt(),
      referenceCode: fields[25] as String?,
      updatedAt: (fields[26] as num?)?.toInt(),
      deletedAt: (fields[27] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, Accident obj) {
    writer
      ..writeByte(28)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.tripId)
      ..writeByte(2)
      ..write(obj.detectedAt)
      ..writeByte(3)
      ..write(obj.eventClass)
      ..writeByte(4)
      ..write(obj.confidence)
      ..writeByte(5)
      ..write(obj.severity)
      ..writeByte(6)
      ..write(obj.modelName)
      ..writeByte(7)
      ..write(obj.modelVersion)
      ..writeByte(8)
      ..write(obj.detectionSource)
      ..writeByte(9)
      ..write(obj.peakAccelG)
      ..writeByte(10)
      ..write(obj.lat)
      ..writeByte(11)
      ..write(obj.lng)
      ..writeByte(12)
      ..write(obj.locationAccuracyM)
      ..writeByte(13)
      ..write(obj.locationTimestamp)
      ..writeByte(14)
      ..write(obj.locationSource)
      ..writeByte(15)
      ..write(obj.speedMps)
      ..writeByte(16)
      ..write(obj.status)
      ..writeByte(17)
      ..write(obj.triggerReason)
      ..writeByte(18)
      ..write(obj.countdownSec)
      ..writeByte(19)
      ..write(obj.countdownStartedAt)
      ..writeByte(20)
      ..write(obj.cancelledAt)
      ..writeByte(21)
      ..write(obj.alertTriggeredAt)
      ..writeByte(22)
      ..write(obj.resolvedAt)
      ..writeByte(23)
      ..write(obj.alertSummary)
      ..writeByte(24)
      ..write(obj.repeatCount)
      ..writeByte(25)
      ..write(obj.referenceCode)
      ..writeByte(26)
      ..write(obj.updatedAt)
      ..writeByte(27)
      ..write(obj.deletedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccidentAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
