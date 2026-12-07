// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'enums.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class TripStatusAdapter extends TypeAdapter<TripStatus> {
  @override
  final typeId = 20;

  @override
  TripStatus read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return TripStatus.unknown;
      case 1:
        return TripStatus.active;
      case 2:
        return TripStatus.completed;
      case 3:
        return TripStatus.interrupted;
      default:
        return TripStatus.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, TripStatus obj) {
    switch (obj) {
      case TripStatus.unknown:
        writer.writeByte(0);
      case TripStatus.active:
        writer.writeByte(1);
      case TripStatus.completed:
        writer.writeByte(2);
      case TripStatus.interrupted:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TripStatusAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class EventClassAdapter extends TypeAdapter<EventClass> {
  @override
  final typeId = 21;

  @override
  EventClass read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return EventClass.unknown;
      case 1:
        return EventClass.nearMiss;
      case 2:
        return EventClass.crash;
      case 3:
        return EventClass.manualSos;
      default:
        return EventClass.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, EventClass obj) {
    switch (obj) {
      case EventClass.unknown:
        writer.writeByte(0);
      case EventClass.nearMiss:
        writer.writeByte(1);
      case EventClass.crash:
        writer.writeByte(2);
      case EventClass.manualSos:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventClassAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class SeverityAdapter extends TypeAdapter<Severity> {
  @override
  final typeId = 22;

  @override
  Severity read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return Severity.unknown;
      case 1:
        return Severity.minor;
      case 2:
        return Severity.moderate;
      case 3:
        return Severity.severe;
      default:
        return Severity.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, Severity obj) {
    switch (obj) {
      case Severity.unknown:
        writer.writeByte(0);
      case Severity.minor:
        writer.writeByte(1);
      case Severity.moderate:
        writer.writeByte(2);
      case Severity.severe:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeverityAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class DetectionSourceAdapter extends TypeAdapter<DetectionSource> {
  @override
  final typeId = 23;

  @override
  DetectionSource read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return DetectionSource.unknown;
      case 1:
        return DetectionSource.aiCnn;
      case 2:
        return DetectionSource.aiRf;
      case 3:
        return DetectionSource.manualSos;
      case 4:
        return DetectionSource.testButton;
      default:
        return DetectionSource.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, DetectionSource obj) {
    switch (obj) {
      case DetectionSource.unknown:
        writer.writeByte(0);
      case DetectionSource.aiCnn:
        writer.writeByte(1);
      case DetectionSource.aiRf:
        writer.writeByte(2);
      case DetectionSource.manualSos:
        writer.writeByte(3);
      case DetectionSource.testButton:
        writer.writeByte(4);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DetectionSourceAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class LocationSourceAdapter extends TypeAdapter<LocationSource> {
  @override
  final typeId = 24;

  @override
  LocationSource read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return LocationSource.none;
      case 1:
        return LocationSource.fresh;
      case 2:
        return LocationSource.lastKnown;
      default:
        return LocationSource.none;
    }
  }

  @override
  void write(BinaryWriter writer, LocationSource obj) {
    switch (obj) {
      case LocationSource.none:
        writer.writeByte(0);
      case LocationSource.fresh:
        writer.writeByte(1);
      case LocationSource.lastKnown:
        writer.writeByte(2);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocationSourceAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AccidentStatusAdapter extends TypeAdapter<AccidentStatus> {
  @override
  final typeId = 25;

  @override
  AccidentStatus read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return AccidentStatus.unknown;
      case 1:
        return AccidentStatus.loggedOnly;
      case 2:
        return AccidentStatus.detected;
      case 3:
        return AccidentStatus.countdown;
      case 4:
        return AccidentStatus.cancelled;
      case 5:
        return AccidentStatus.alertTriggered;
      case 6:
        return AccidentStatus.resolved;
      case 7:
        return AccidentStatus.expired;
      default:
        return AccidentStatus.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, AccidentStatus obj) {
    switch (obj) {
      case AccidentStatus.unknown:
        writer.writeByte(0);
      case AccidentStatus.loggedOnly:
        writer.writeByte(1);
      case AccidentStatus.detected:
        writer.writeByte(2);
      case AccidentStatus.countdown:
        writer.writeByte(3);
      case AccidentStatus.cancelled:
        writer.writeByte(4);
      case AccidentStatus.alertTriggered:
        writer.writeByte(5);
      case AccidentStatus.resolved:
        writer.writeByte(6);
      case AccidentStatus.expired:
        writer.writeByte(7);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccidentStatusAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class TriggerReasonAdapter extends TypeAdapter<TriggerReason> {
  @override
  final typeId = 26;

  @override
  TriggerReason read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return TriggerReason.none;
      case 1:
        return TriggerReason.countdownExpired;
      case 2:
        return TriggerReason.immediatePolicy;
      case 3:
        return TriggerReason.manualSos;
      case 4:
        return TriggerReason.recoveryAfterRestart;
      default:
        return TriggerReason.none;
    }
  }

  @override
  void write(BinaryWriter writer, TriggerReason obj) {
    switch (obj) {
      case TriggerReason.none:
        writer.writeByte(0);
      case TriggerReason.countdownExpired:
        writer.writeByte(1);
      case TriggerReason.immediatePolicy:
        writer.writeByte(2);
      case TriggerReason.manualSos:
        writer.writeByte(3);
      case TriggerReason.recoveryAfterRestart:
        writer.writeByte(4);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TriggerReasonAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AlertSummaryAdapter extends TypeAdapter<AlertSummary> {
  @override
  final typeId = 27;

  @override
  AlertSummary read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return AlertSummary.none;
      case 1:
        return AlertSummary.pending;
      case 2:
        return AlertSummary.partial;
      case 3:
        return AlertSummary.sent;
      case 4:
        return AlertSummary.failed;
      default:
        return AlertSummary.none;
    }
  }

  @override
  void write(BinaryWriter writer, AlertSummary obj) {
    switch (obj) {
      case AlertSummary.none:
        writer.writeByte(0);
      case AlertSummary.pending:
        writer.writeByte(1);
      case AlertSummary.partial:
        writer.writeByte(2);
      case AlertSummary.sent:
        writer.writeByte(3);
      case AlertSummary.failed:
        writer.writeByte(4);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlertSummaryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AlertChannelAdapter extends TypeAdapter<AlertChannel> {
  @override
  final typeId = 28;

  @override
  AlertChannel read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return AlertChannel.unknown;
      case 1:
        return AlertChannel.sms;
      case 2:
        return AlertChannel.call;
      case 3:
        return AlertChannel.internet;
      default:
        return AlertChannel.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, AlertChannel obj) {
    switch (obj) {
      case AlertChannel.unknown:
        writer.writeByte(0);
      case AlertChannel.sms:
        writer.writeByte(1);
      case AlertChannel.call:
        writer.writeByte(2);
      case AlertChannel.internet:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlertChannelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AlertKindAdapter extends TypeAdapter<AlertKind> {
  @override
  final typeId = 29;

  @override
  AlertKind read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 1:
        return AlertKind.initial;
      case 2:
        return AlertKind.cancellation;
      case 3:
        return AlertKind.update;
      default:
        return AlertKind.initial;
    }
  }

  @override
  void write(BinaryWriter writer, AlertKind obj) {
    switch (obj) {
      case AlertKind.initial:
        writer.writeByte(1);
      case AlertKind.cancellation:
        writer.writeByte(2);
      case AlertKind.update:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlertKindAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AlertStatusAdapter extends TypeAdapter<AlertStatus> {
  @override
  final typeId = 30;

  @override
  AlertStatus read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return AlertStatus.unknown;
      case 1:
        return AlertStatus.queued;
      case 2:
        return AlertStatus.sending;
      case 3:
        return AlertStatus.sentToCarrier;
      case 4:
        return AlertStatus.delivered;
      case 5:
        return AlertStatus.failed;
      case 6:
        return AlertStatus.cancelled;
      case 7:
        return AlertStatus.abandoned;
      case 8:
        return AlertStatus.composerOpened;
      default:
        return AlertStatus.unknown;
    }
  }

  @override
  void write(BinaryWriter writer, AlertStatus obj) {
    switch (obj) {
      case AlertStatus.unknown:
        writer.writeByte(0);
      case AlertStatus.queued:
        writer.writeByte(1);
      case AlertStatus.sending:
        writer.writeByte(2);
      case AlertStatus.sentToCarrier:
        writer.writeByte(3);
      case AlertStatus.delivered:
        writer.writeByte(4);
      case AlertStatus.failed:
        writer.writeByte(5);
      case AlertStatus.cancelled:
        writer.writeByte(6);
      case AlertStatus.abandoned:
        writer.writeByte(7);
      case AlertStatus.composerOpened:
        writer.writeByte(8);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlertStatusAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class AlertPolicyAdapter extends TypeAdapter<AlertPolicy> {
  @override
  final typeId = 31;

  @override
  AlertPolicy read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 1:
        return AlertPolicy.countdownAlways;
      case 2:
        return AlertPolicy.immediateOnHighConfidence;
      default:
        return AlertPolicy.countdownAlways;
    }
  }

  @override
  void write(BinaryWriter writer, AlertPolicy obj) {
    switch (obj) {
      case AlertPolicy.countdownAlways:
        writer.writeByte(1);
      case AlertPolicy.immediateOnHighConfidence:
        writer.writeByte(2);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlertPolicyAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class LogLevelAdapter extends TypeAdapter<LogLevel> {
  @override
  final typeId = 32;

  @override
  LogLevel read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 1:
        return LogLevel.info;
      case 2:
        return LogLevel.warning;
      case 3:
        return LogLevel.error;
      default:
        return LogLevel.info;
    }
  }

  @override
  void write(BinaryWriter writer, LogLevel obj) {
    switch (obj) {
      case LogLevel.info:
        writer.writeByte(1);
      case LogLevel.warning:
        writer.writeByte(2);
      case LogLevel.error:
        writer.writeByte(3);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogLevelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
