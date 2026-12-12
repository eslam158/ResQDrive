// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_settings.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class AppSettingsAdapter extends TypeAdapter<AppSettings> {
  @override
  final typeId = 1;

  @override
  AppSettings read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return AppSettings(
      countdownSec: fields[0] == null ? 10 : (fields[0] as num).toInt(),
      soundEnabled: fields[1] == null ? true : fields[1] as bool,
      vibrationEnabled: fields[2] == null ? true : fields[2] as bool,
      automaticMonitoring: fields[3] == null ? false : fields[3] as bool,
      alertPolicy: fields[4] == null
          ? AlertPolicy.countdownAlways
          : fields[4] as AlertPolicy,
      detectionThreshold:
          fields[5] == null ? 0.70 : (fields[5] as num).toDouble(),
      immediateAlertThreshold:
          fields[6] == null ? 0.90 : (fields[6] as num).toDouble(),
      gpsFreshFixTimeoutSec: fields[7] == null ? 5 : (fields[7] as num).toInt(),
      maxRetries: fields[8] == null ? 8 : (fields[8] as num).toInt(),
      sendCancellationUpdate: fields[9] == null ? true : fields[9] as bool,
      userDisplayName: fields[10] as String?,
      isDarkMode: fields[11] == null ? true : fields[11] as bool,
      languageCode: fields[12] == null ? 'ar' : fields[12] as String,
      debugLogging: fields[13] == null ? false : fields[13] as bool,
      onboardingCompleted: fields[14] == null ? false : fields[14] as bool,
      updatedAt: (fields[15] as num?)?.toInt(),
      emergencyConsentAccepted: fields[16] == null ? false : fields[16] as bool,
      emergencyConsentAcceptedAtMs: (fields[17] as num?)?.toInt(),
      emergencyConsentVersion: fields[18] as String?,
      locationSharingConsentAccepted:
          fields[19] == null ? false : fields[19] as bool,
      locationSharingConsentAcceptedAtMs: (fields[20] as num?)?.toInt(),
      autoCallEmergency: fields[21] == null ? false : fields[21] as bool,
    );
  }

  @override
  void write(BinaryWriter writer, AppSettings obj) {
    writer
      ..writeByte(22)
      ..writeByte(0)
      ..write(obj.countdownSec)
      ..writeByte(1)
      ..write(obj.soundEnabled)
      ..writeByte(2)
      ..write(obj.vibrationEnabled)
      ..writeByte(3)
      ..write(obj.automaticMonitoring)
      ..writeByte(4)
      ..write(obj.alertPolicy)
      ..writeByte(5)
      ..write(obj.detectionThreshold)
      ..writeByte(6)
      ..write(obj.immediateAlertThreshold)
      ..writeByte(7)
      ..write(obj.gpsFreshFixTimeoutSec)
      ..writeByte(8)
      ..write(obj.maxRetries)
      ..writeByte(9)
      ..write(obj.sendCancellationUpdate)
      ..writeByte(10)
      ..write(obj.userDisplayName)
      ..writeByte(11)
      ..write(obj.isDarkMode)
      ..writeByte(12)
      ..write(obj.languageCode)
      ..writeByte(13)
      ..write(obj.debugLogging)
      ..writeByte(14)
      ..write(obj.onboardingCompleted)
      ..writeByte(15)
      ..write(obj.updatedAt)
      ..writeByte(16)
      ..write(obj.emergencyConsentAccepted)
      ..writeByte(17)
      ..write(obj.emergencyConsentAcceptedAtMs)
      ..writeByte(18)
      ..write(obj.emergencyConsentVersion)
      ..writeByte(19)
      ..write(obj.locationSharingConsentAccepted)
      ..writeByte(20)
      ..write(obj.locationSharingConsentAcceptedAtMs)
      ..writeByte(21)
      ..write(obj.autoCallEmergency);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettingsAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
