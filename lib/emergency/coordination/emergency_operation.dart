/// Channel-agnostic emergency operation states.
///
/// These states are intentionally explicit to avoid fake success:
/// - composer opened / dialer opened => REQUIRES_USER_ACTION
/// - provider accepted != delivered
enum EmergencyOperationStatus {
  notStarted,
  pending,
  inProgress,
  requiresUserAction,
  acceptedByProvider,
  sent,
  delivered,
  failed,
  retryScheduled,
  cancelled,
  unavailable,
  blockedByPermission,
  blockedByPolicy,
}

enum EmergencyChannelKind { sms, whatsapp, emergencyCall }

class EmergencyOperationRecord {
  const EmergencyOperationRecord({
    required this.operationId,
    required this.incidentId,
    required this.recipientId,
    required this.channel,
    required this.status,
    required this.attemptCount,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.nextRetryAtMs,
    this.providerReference,
    this.idempotencyKey,
    this.lastErrorCategory,
    this.lastErrorMessage,
  });

  final String operationId;
  final String incidentId;
  final String recipientId;
  final EmergencyChannelKind channel;
  final EmergencyOperationStatus status;
  final int attemptCount;
  final int createdAtMs;
  final int updatedAtMs;
  final int? nextRetryAtMs;
  final String? providerReference;
  final String? idempotencyKey;
  final String? lastErrorCategory;
  final String? lastErrorMessage;

  EmergencyOperationRecord copyWith({
    EmergencyOperationStatus? status,
    int? attemptCount,
    int? updatedAtMs,
    Object? nextRetryAtMs = _unset,
    Object? providerReference = _unset,
    Object? lastErrorCategory = _unset,
    Object? lastErrorMessage = _unset,
  }) {
    return EmergencyOperationRecord(
      operationId: operationId,
      incidentId: incidentId,
      recipientId: recipientId,
      channel: channel,
      status: status ?? this.status,
      attemptCount: attemptCount ?? this.attemptCount,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      nextRetryAtMs: identical(nextRetryAtMs, _unset)
          ? this.nextRetryAtMs
          : nextRetryAtMs as int?,
      providerReference: identical(providerReference, _unset)
          ? this.providerReference
          : providerReference as String?,
      idempotencyKey: idempotencyKey,
      lastErrorCategory: identical(lastErrorCategory, _unset)
          ? this.lastErrorCategory
          : lastErrorCategory as String?,
      lastErrorMessage: identical(lastErrorMessage, _unset)
          ? this.lastErrorMessage
          : lastErrorMessage as String?,
    );
  }

  static const Object _unset = Object();
}
