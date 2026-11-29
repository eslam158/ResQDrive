import 'package:hive_ce/hive_ce.dart';

import '../enums/enums.dart';
import '../util/ids.dart';
import '../util/time.dart';

part 'emergency_alert.g.dart';

const Object _unset = Object();

/// One alert per contact × channel × kind (typeId 5).
///
/// The key is deterministic: `{accidentId}:{contactId}:{channel}:{kind}`.
/// The same record also acts as the pending queue (status queued/sending/
/// failed) — there is no separate pending-alerts box.
@HiveType(typeId: 5)
class EmergencyAlert {
  EmergencyAlert({
    required this.id,
    required this.accidentId,
    required this.contactId,
    required this.contactNameSnapshot,
    required this.phoneSnapshot,
    required this.channel,
    required this.kind,
    required this.message,
    required this.status,
    this.retryCount = 0,
    this.nextRetryAt,
    int? createdAt,
    this.lastAttemptAt,
    this.sentAt,
    this.deliveredAt,
    this.errorCode,
    this.errorMessage,
    int? updatedAt,
    this.deletedAt,
  })  : createdAt = createdAt ?? nowMs(),
        updatedAt = updatedAt ?? nowMs();

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String accidentId;

  /// May reference a contact that no longer exists; the snapshot fields below
  /// keep history readable after the contact is deleted.
  @HiveField(2)
  final String contactId;

  @HiveField(3)
  final String contactNameSnapshot;

  /// E.164 at the time the alert was created.
  @HiveField(4)
  final String phoneSnapshot;

  @HiveField(5)
  final AlertChannel channel;

  @HiveField(6)
  final AlertKind kind;

  /// The exact text handed to the sender.
  @HiveField(7)
  final String message;

  @HiveField(8)
  final AlertStatus status;

  @HiveField(9)
  final int retryCount;

  @HiveField(10)
  final int? nextRetryAt;

  @HiveField(11)
  final int createdAt;

  @HiveField(12)
  final int? lastAttemptAt;

  @HiveField(13)
  final int? sentAt;

  @HiveField(14)
  final int? deliveredAt;

  /// e.g. `NO_SERVICE`, `RESENT_AFTER_CRASH`, `RESTORED_NOT_SENT`.
  @HiveField(15)
  final String? errorCode;

  @HiveField(16)
  final String? errorMessage;

  /// Sync field. Set by the repository on every write.
  @HiveField(17)
  final int updatedAt;

  /// Tombstone.
  @HiveField(18)
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get isPending =>
      status == AlertStatus.queued ||
      status == AlertStatus.sending ||
      status == AlertStatus.failed;

  static String buildId({
    required String accidentId,
    required String contactId,
    required AlertChannel channel,
    required AlertKind kind,
  }) =>
      IdGenerator.alertId(
        accidentId: accidentId,
        contactId: contactId,
        channel: channel,
        kind: kind,
      );

  EmergencyAlert copyWith({
    String? id,
    String? accidentId,
    String? contactId,
    String? contactNameSnapshot,
    String? phoneSnapshot,
    AlertChannel? channel,
    AlertKind? kind,
    String? message,
    AlertStatus? status,
    int? retryCount,
    Object? nextRetryAt = _unset,
    int? createdAt,
    Object? lastAttemptAt = _unset,
    Object? sentAt = _unset,
    Object? deliveredAt = _unset,
    Object? errorCode = _unset,
    Object? errorMessage = _unset,
    int? updatedAt,
    Object? deletedAt = _unset,
  }) =>
      EmergencyAlert(
        id: id ?? this.id,
        accidentId: accidentId ?? this.accidentId,
        contactId: contactId ?? this.contactId,
        contactNameSnapshot: contactNameSnapshot ?? this.contactNameSnapshot,
        phoneSnapshot: phoneSnapshot ?? this.phoneSnapshot,
        channel: channel ?? this.channel,
        kind: kind ?? this.kind,
        message: message ?? this.message,
        status: status ?? this.status,
        retryCount: retryCount ?? this.retryCount,
        nextRetryAt: identical(nextRetryAt, _unset)
            ? this.nextRetryAt
            : nextRetryAt as int?,
        createdAt: createdAt ?? this.createdAt,
        lastAttemptAt: identical(lastAttemptAt, _unset)
            ? this.lastAttemptAt
            : lastAttemptAt as int?,
        sentAt: identical(sentAt, _unset) ? this.sentAt : sentAt as int?,
        deliveredAt: identical(deliveredAt, _unset)
            ? this.deliveredAt
            : deliveredAt as int?,
        errorCode: identical(errorCode, _unset)
            ? this.errorCode
            : errorCode as String?,
        errorMessage: identical(errorMessage, _unset)
            ? this.errorMessage
            : errorMessage as String?,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt:
            identical(deletedAt, _unset) ? this.deletedAt : deletedAt as int?,
      );
}

