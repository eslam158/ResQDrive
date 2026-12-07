import 'dart:async';
import 'dart:math' as math;

import 'package:hive_ce/hive_ce.dart';

import '../db/app_database.dart';
import '../db/serial_queue.dart';
import '../models/emergency_contact.dart';
import '../util/phone_normalizer.dart';
import '../util/result.dart';
import '../util/time.dart';

/// Public contacts contract (docs/04 §1).
///
/// Rules enforced by the implementation: E.164 uniqueness, 1–60 character
/// names, priorities 1..N, at most five active contacts, and soft delete
/// (`deletedAt`). Reads hide tombstones. `activeOrdered()` is synchronous and
/// in-memory for the emergency path.
abstract interface class ContactsRepository {
  factory ContactsRepository(AppDatabase db, {void Function()? onChanged}) =
      HiveContactsRepository;

  static const int maxActiveContacts = 5;
  static const int maxNameLength = 60;

  /// Active, non-deleted contacts sorted by priority (1 = first).
  List<EmergencyContact> activeOrdered();

  /// Every non-deleted contact, sorted by priority.
  List<EmergencyContact> all();

  /// A non-deleted contact, or `null`.
  EmergencyContact? byId(String id);

  /// Emits the current list immediately, then after every write.
  Stream<List<EmergencyContact>> watchAll();

  /// Adds a contact after normalizing [rawPhone].
  Future<Result<EmergencyContact>> add(
    String name,
    String rawPhone, {
    String? relationship,
  });

  /// Updates editable fields. Priority changes only through [reorder].
  Future<Result<void>> update(EmergencyContact contact);

  /// Soft-deletes a contact and renumbers the remaining priorities.
  Future<void> remove(String id);

  /// Applies [idsInPriorityOrder] first, then the remaining contacts in their
  /// existing order, and writes unique priorities 1..N.
  Future<void> reorder(List<String> idsInPriorityOrder);
}

/// Hive-backed [ContactsRepository].
class HiveContactsRepository implements ContactsRepository {
  HiveContactsRepository(this._db, {void Function()? onChanged})
      : _queue = SerialQueue(),
        _onChanged = onChanged;

  static const int maxActiveContacts = 5;
  static const int maxNameLength = 60;

  final AppDatabase _db;
  final SerialQueue _queue;

  /// Called after every persisted write (add/update/remove/reorder) so the
  /// caller can refresh the native snapshot (docs/04 §6). It must never block
  /// or throw into the write path.
  final void Function()? _onChanged;

  Box<EmergencyContact> get _box => _db.contactsBox;

  /// Active, non-deleted contacts sorted by priority (1 = first).
  @override
  List<EmergencyContact> activeOrdered() {
    final contacts = _liveContacts().where((c) => c.isActive).toList()
      ..sort(_byPriority);
    return List<EmergencyContact>.unmodifiable(contacts);
  }

  /// Every non-deleted contact, sorted by priority.
  @override
  List<EmergencyContact> all() {
    final contacts = _liveContacts()..sort(_byPriority);
    return List<EmergencyContact>.unmodifiable(contacts);
  }

  /// A non-deleted contact, or `null`.
  @override
  EmergencyContact? byId(String id) {
    final contact = _box.get(id);
    if (contact == null || contact.isDeleted) return null;
    return contact;
  }

  /// Emits the current list immediately, then after every write.
  @override
  Stream<List<EmergencyContact>> watchAll() async* {
    yield all();
    await for (final _ in _box.watch()) {
      yield all();
    }
  }

  /// Adds a contact after normalizing [rawPhone].
  @override
  Future<Result<EmergencyContact>> add(
    String name,
    String rawPhone, {
    String? relationship,
  }) {
    return _queue.run(() async {
      final cleanName = name.trim();
      final nameError = _validateName(cleanName);
      if (nameError != null) return Result<EmergencyContact>.failure(nameError);

      final phone = PhoneNormalizer.normalize(rawPhone);
      if (phone == null) {
        return Result<EmergencyContact>.failure(
          const ResultError(
            ResultErrorCode.invalidPhone,
            'Enter a valid phone number (Egyptian mobile or international +country code).',
          ),
        );
      }

      final live = _liveContacts();
      if (live.any((c) => c.phoneE164 == phone)) {
        return Result<EmergencyContact>.failure(
          const ResultError(
            ResultErrorCode.duplicatePhone,
            'This phone number is already saved.',
          ),
        );
      }
      if (live.where((c) => c.isActive).length >= maxActiveContacts) {
        return Result<EmergencyContact>.failure(
          const ResultError(
            ResultErrorCode.maxActiveContacts,
            'You can have at most $maxActiveContacts active contacts.',
          ),
        );
      }

      final now = nowMs();
      final contact = EmergencyContact(
        id: _db.ids.v4(),
        name: cleanName,
        phoneE164: phone,
        phoneDisplay: rawPhone,
        priority:
            live.isEmpty ? 1 : live.map((c) => c.priority).reduce(math.max) + 1,
        isActive: true,
        relationship: _cleanRelationship(relationship),
        createdAt: now,
        updatedAt: now,
      );
      await _box.put(contact.id, contact);
      _onChanged?.call();
      return Result<EmergencyContact>.success(contact);
    });
  }

  /// Updates editable fields. Priority changes only through [reorder].
  @override
  Future<Result<void>> update(EmergencyContact contact) {
    return _queue.run(() async {
      final existing = _box.get(contact.id);
      if (existing == null || existing.isDeleted) {
        return Result<void>.failure(
          const ResultError(ResultErrorCode.notFound, 'Contact not found.'),
        );
      }

      final cleanName = contact.name.trim();
      final nameError = _validateName(cleanName);
      if (nameError != null) return Result<void>.failure(nameError);

      final phone = PhoneNormalizer.normalize(contact.phoneE164);
      if (phone == null) {
        return Result<void>.failure(
          const ResultError(
            ResultErrorCode.invalidPhone,
            'Enter a valid phone number (Egyptian mobile or international +country code).',
          ),
        );
      }

      final live = _liveContacts();
      if (live.any((c) => c.id != existing.id && c.phoneE164 == phone)) {
        return Result<void>.failure(
          const ResultError(
            ResultErrorCode.duplicatePhone,
            'This phone number is already saved.',
          ),
        );
      }
      if (contact.isActive &&
          !existing.isActive &&
          live.where((c) => c.id != existing.id && c.isActive).length >=
              maxActiveContacts) {
        return Result<void>.failure(
          const ResultError(
            ResultErrorCode.maxActiveContacts,
            'You can have at most $maxActiveContacts active contacts.',
          ),
        );
      }

      await _box.put(
        existing.id,
        existing.copyWith(
          name: cleanName,
          phoneE164: phone,
          phoneDisplay: contact.phoneDisplay.isEmpty
              ? contact.phoneE164
              : contact.phoneDisplay,
          isActive: contact.isActive,
          relationship: _cleanRelationship(contact.relationship),
          updatedAt: nowMs(),
        ),
      );
      _onChanged?.call();
      return Result<void>.ok();
    });
  }

  /// Soft-deletes a contact and renumbers the remaining priorities.
  @override
  Future<void> remove(String id) {
    return _queue.run(() async {
      final existing = _box.get(id);
      if (existing == null || existing.isDeleted) return;
      final now = nowMs();
      await _box.put(
        id,
        existing.copyWith(deletedAt: now, updatedAt: now),
      );
      await _renumber(now);
      _onChanged?.call();
    });
  }

  /// Applies [idsInPriorityOrder] first, then the remaining contacts in their
  /// existing order, and writes unique priorities 1..N.
  @override
  Future<void> reorder(List<String> idsInPriorityOrder) {
    return _queue.run(() async {
      final seen = <String>{};
      for (final id in idsInPriorityOrder) {
        if (!seen.add(id)) {
          throw ArgumentError.value(id, 'idsInPriorityOrder', 'Duplicate id');
        }
        final contact = _box.get(id);
        if (contact == null || contact.isDeleted) {
          throw ArgumentError.value(id, 'idsInPriorityOrder', 'Unknown id');
        }
      }

      final remaining = _liveContacts()
          .where((c) => !seen.contains(c.id))
          .toList()
        ..sort(_byPriority);
      final orderedIds = <String>[
        ...idsInPriorityOrder,
        ...remaining.map((c) => c.id),
      ];
      final now = nowMs();
      final updates = <String, EmergencyContact>{};
      for (var index = 0; index < orderedIds.length; index++) {
        final contact = _box.get(orderedIds[index])!;
        final priority = index + 1;
        if (contact.priority != priority) {
          updates[contact.id] =
              contact.copyWith(priority: priority, updatedAt: now);
        }
      }
      if (updates.isNotEmpty) {
        await _box.putAll(updates);
        _onChanged?.call();
      }
    });
  }

  List<EmergencyContact> _liveContacts() =>
      _box.values.where((c) => !c.isDeleted).toList();

  Future<void> _renumber(int now) async {
    final live = _liveContacts()..sort(_byPriority);
    final updates = <String, EmergencyContact>{};
    for (var index = 0; index < live.length; index++) {
      final contact = live[index];
      final priority = index + 1;
      if (contact.priority != priority) {
        updates[contact.id] =
            contact.copyWith(priority: priority, updatedAt: now);
      }
    }
    if (updates.isNotEmpty) await _box.putAll(updates);
  }

  static ResultError? _validateName(String name) {
    if (name.isEmpty) {
      return const ResultError(
        ResultErrorCode.invalidName,
        'Enter a name.',
      );
    }
    if (name.length > maxNameLength) {
      return const ResultError(
        ResultErrorCode.invalidName,
        'Name must be $maxNameLength characters or fewer.',
      );
    }
    return null;
  }

  static String? _cleanRelationship(String? relationship) {
    final trimmed = relationship?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static int _byPriority(EmergencyContact a, EmergencyContact b) {
    final byPriority = a.priority.compareTo(b.priority);
    if (byPriority != 0) return byPriority;
    return a.createdAt.compareTo(b.createdAt);
  }
}
