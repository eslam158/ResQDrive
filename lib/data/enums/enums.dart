// Stable enum codes for ResQDrive.
//
// Rules (see docs/03_DATA_MODELS.md):
//  * Every enum is stored by an explicit, stable int code.
//  * Codes are append-only. Never reorder, rename or reuse a code.
//  * `unknown = 0` is the safe fallback wherever the enum defines it.
//
// The `code` field is the single source of truth used by the cloud mapper.
// The Hive adapter is generated from the @HiveField indices on each value,
// which must always equal `code` (locked by test/data/phase1_test.dart).
//
// NOTE: the `code` field is intentionally not annotated with @HiveField. The
// hive_ce generator only persists enum values for enums, so it is ignored.

import 'package:hive_ce/hive_ce.dart';

part 'enums.g.dart';

@HiveType(typeId: 20)
enum TripStatus {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  active(1),
  @HiveField(2)
  completed(2),
  @HiveField(3)
  interrupted(3);

  const TripStatus(this.code);

  final int code;

  static TripStatus fromCode(int? code) => values
      .firstWhere((v) => v.code == code, orElse: () => TripStatus.unknown);
}

@HiveType(typeId: 21)
enum EventClass {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  nearMiss(1),
  @HiveField(2)
  crash(2),
  @HiveField(3)
  manualSos(3);

  const EventClass(this.code);

  final int code;

  static EventClass fromCode(int? code) => values
      .firstWhere((v) => v.code == code, orElse: () => EventClass.unknown);
}

@HiveType(typeId: 22)
enum Severity {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  minor(1),
  @HiveField(2)
  moderate(2),
  @HiveField(3)
  severe(3);

  const Severity(this.code);

  final int code;

  static Severity fromCode(int? code) =>
      values.firstWhere((v) => v.code == code, orElse: () => Severity.unknown);
}

@HiveType(typeId: 23)
enum DetectionSource {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  aiCnn(1),
  @HiveField(2)
  aiRf(2),
  @HiveField(3)
  manualSos(3),
  @HiveField(4)
  testButton(4);

  const DetectionSource(this.code);

  final int code;

  static DetectionSource fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => DetectionSource.unknown,
      );
}

@HiveType(typeId: 24)
enum LocationSource {
  @HiveField(0)
  none(0),
  @HiveField(1)
  fresh(1),
  @HiveField(2)
  lastKnown(2);

  const LocationSource(this.code);

  final int code;

  static LocationSource fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => LocationSource.none,
      );
}

@HiveType(typeId: 25)
enum AccidentStatus {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  loggedOnly(1),
  @HiveField(2)
  detected(2),
  @HiveField(3)
  countdown(3),
  @HiveField(4)
  cancelled(4),
  @HiveField(5)
  alertTriggered(5),
  @HiveField(6)
  resolved(6),
  @HiveField(7)
  expired(7);

  const AccidentStatus(this.code);

  final int code;

  static AccidentStatus fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => AccidentStatus.unknown,
      );
}

@HiveType(typeId: 26)
enum TriggerReason {
  @HiveField(0)
  none(0),
  @HiveField(1)
  countdownExpired(1),
  @HiveField(2)
  immediatePolicy(2),
  @HiveField(3)
  manualSos(3),
  @HiveField(4)
  recoveryAfterRestart(4);

  const TriggerReason(this.code);

  final int code;

  static TriggerReason fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => TriggerReason.none,
      );
}

@HiveType(typeId: 27)
enum AlertSummary {
  @HiveField(0)
  none(0),
  @HiveField(1)
  pending(1),
  @HiveField(2)
  partial(2),
  @HiveField(3)
  sent(3),
  @HiveField(4)
  failed(4);

  const AlertSummary(this.code);

  final int code;

  static AlertSummary fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => AlertSummary.none,
      );
}

@HiveType(typeId: 28)
enum AlertChannel {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  sms(1),
  @HiveField(2)
  call(2),
  @HiveField(3)
  internet(3);

  const AlertChannel(this.code);

  final int code;

  static AlertChannel fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => AlertChannel.unknown,
      );
}

/// AlertKind intentionally has no `unknown` code (docs/03). A corrupt/unknown
/// code falls back to `initial`, which is the safest message to (re)send.
@HiveType(typeId: 29)
enum AlertKind {
  @HiveField(1)
  initial(1),
  @HiveField(2)
  cancellation(2),
  @HiveField(3)
  update(3);

  const AlertKind(this.code);

  final int code;

  static AlertKind fromCode(int? code) =>
      values.firstWhere((v) => v.code == code, orElse: () => AlertKind.initial);
}

@HiveType(typeId: 30)
enum AlertStatus {
  @HiveField(0)
  unknown(0),
  @HiveField(1)
  queued(1),
  @HiveField(2)
  sending(2),
  @HiveField(3)
  sentToCarrier(3),
  @HiveField(4)
  delivered(4),
  @HiveField(5)
  failed(5),
  @HiveField(6)
  cancelled(6),
  @HiveField(7)
  abandoned(7),
  // Append-only: composer was opened; user confirmation/send not verified.
  @HiveField(8)
  composerOpened(8);

  const AlertStatus(this.code);

  final int code;

  static AlertStatus fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => AlertStatus.unknown,
      );
}

@HiveType(typeId: 31)
enum AlertPolicy {
  @HiveField(1)
  countdownAlways(1),
  @HiveField(2)
  immediateOnHighConfidence(2);

  const AlertPolicy(this.code);

  final int code;

  static AlertPolicy fromCode(int? code) => values.firstWhere(
        (v) => v.code == code,
        orElse: () => AlertPolicy.countdownAlways,
      );
}

@HiveType(typeId: 32)
enum LogLevel {
  @HiveField(1)
  info(1),
  @HiveField(2)
  warning(2),
  @HiveField(3)
  error(3);

  const LogLevel(this.code);

  final int code;

  static LogLevel fromCode(int? code) =>
      values.firstWhere((v) => v.code == code, orElse: () => LogLevel.info);
}
