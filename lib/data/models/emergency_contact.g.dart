// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'emergency_contact.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class EmergencyContactAdapter extends TypeAdapter<EmergencyContact> {
  @override
  final typeId = 2;

  @override
  EmergencyContact read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    final consentRaw = fields[10];
    EmergencyRecipientConsentStatus consent =
        EmergencyRecipientConsentStatus.pending;
    if (consentRaw is int &&
        consentRaw >= 0 &&
        consentRaw < EmergencyRecipientConsentStatus.values.length) {
      consent = EmergencyRecipientConsentStatus.values[consentRaw];
    } else if (consentRaw is String) {
      consent = EmergencyRecipientConsentStatus.values.firstWhere(
        (e) => e.name == consentRaw,
        orElse: () => EmergencyRecipientConsentStatus.pending,
      );
    }
    return EmergencyContact(
      id: fields[0] as String,
      name: fields[1] as String,
      phoneE164: fields[2] as String,
      phoneDisplay: fields[3] as String,
      priority: (fields[4] as num).toInt(),
      isActive: fields[5] == null ? true : fields[5] as bool,
      relationship: fields[6] as String?,
      createdAt: (fields[7] as num?)?.toInt(),
      updatedAt: (fields[8] as num?)?.toInt(),
      deletedAt: (fields[9] as num?)?.toInt(),
      consentStatus: consent,
      consentUpdatedAtMs: (fields[11] as num?)?.toInt(),
      consentSource: fields[12] as String?,
      consentNotes: fields[13] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, EmergencyContact obj) {
    writer
      ..writeByte(14)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.phoneE164)
      ..writeByte(3)
      ..write(obj.phoneDisplay)
      ..writeByte(4)
      ..write(obj.priority)
      ..writeByte(5)
      ..write(obj.isActive)
      ..writeByte(6)
      ..write(obj.relationship)
      ..writeByte(7)
      ..write(obj.createdAt)
      ..writeByte(8)
      ..write(obj.updatedAt)
      ..writeByte(9)
      ..write(obj.deletedAt)
      ..writeByte(10)
      ..write(obj.consentStatus.index)
      ..writeByte(11)
      ..write(obj.consentUpdatedAtMs)
      ..writeByte(12)
      ..write(obj.consentSource)
      ..writeByte(13)
      ..write(obj.consentNotes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmergencyContactAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
