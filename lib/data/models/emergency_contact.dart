import 'package:hive_ce/hive_ce.dart';

import '../util/time.dart';

part 'emergency_contact.g.dart';

const Object _unset = Object();

/// Recipient consent for receiving emergency notifications.
/// Adding a number does NOT imply consent.
enum EmergencyRecipientConsentStatus {
  pending,
  confirmed,
  withdrawn,
  unreachable,
}

/// An emergency contact (typeId 2, key = `id`).
///
/// `phoneE164` is unique (enforced by the repository); `phoneDisplay` keeps
/// exactly what the user typed so the UI can show it back.
@HiveType(typeId: 2)
class EmergencyContact {
  EmergencyContact({
    required this.id,
    required this.name,
    required this.phoneE164,
    required this.phoneDisplay,
    required this.priority,
    this.isActive = true,
    this.relationship,
    int? createdAt,
    int? updatedAt,
    this.deletedAt,
    this.consentStatus = EmergencyRecipientConsentStatus.pending,
    this.consentUpdatedAtMs,
    this.consentSource,
    this.consentNotes,
  })  : createdAt = createdAt ?? nowMs(),
        updatedAt = updatedAt ?? nowMs();

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String name;

  @HiveField(2)
  final String phoneE164;

  @HiveField(3)
  final String phoneDisplay;

  /// 1 = first to be alerted. Unique, re-numbered on reorder.
  @HiveField(4)
  final int priority;

  @HiveField(5)
  final bool isActive;

  @HiveField(6)
  final String? relationship;

  @HiveField(7)
  final int createdAt;

  /// Sync field. Set by the repository on every write.
  @HiveField(8)
  final int updatedAt;

  /// Tombstone. Reads must hide contacts with a non-null value.
  @HiveField(9)
  final int? deletedAt;

  /// Recipient-side consent status. Default is pending (no implicit consent).
  @HiveField(10)
  final EmergencyRecipientConsentStatus consentStatus;

  @HiveField(11)
  final int? consentUpdatedAtMs;

  /// How consent was obtained/withdrawn (e.g. verbal, in_person, message_reply).
  @HiveField(12)
  final String? consentSource;

  /// Free-form operator note; avoid sensitive data.
  @HiveField(13)
  final String? consentNotes;

  bool get isDeleted => deletedAt != null;
  bool get hasConfirmedConsent =>
      consentStatus == EmergencyRecipientConsentStatus.confirmed;

  EmergencyContact copyWith({
    String? id,
    String? name,
    String? phoneE164,
    String? phoneDisplay,
    int? priority,
    bool? isActive,
    Object? relationship = _unset,
    int? createdAt,
    int? updatedAt,
    Object? deletedAt = _unset,
    EmergencyRecipientConsentStatus? consentStatus,
    Object? consentUpdatedAtMs = _unset,
    Object? consentSource = _unset,
    Object? consentNotes = _unset,
  }) =>
      EmergencyContact(
        id: id ?? this.id,
        name: name ?? this.name,
        phoneE164: phoneE164 ?? this.phoneE164,
        phoneDisplay: phoneDisplay ?? this.phoneDisplay,
        priority: priority ?? this.priority,
        isActive: isActive ?? this.isActive,
        relationship: identical(relationship, _unset)
            ? this.relationship
            : relationship as String?,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt:
            identical(deletedAt, _unset) ? this.deletedAt : deletedAt as int?,
        consentStatus: consentStatus ?? this.consentStatus,
        consentUpdatedAtMs: identical(consentUpdatedAtMs, _unset)
            ? this.consentUpdatedAtMs
            : consentUpdatedAtMs as int?,
        consentSource: identical(consentSource, _unset)
            ? this.consentSource
            : consentSource as String?,
        consentNotes: identical(consentNotes, _unset)
            ? this.consentNotes
            : consentNotes as String?,
      );
}
