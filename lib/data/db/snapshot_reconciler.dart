import 'package:hive_ce/hive_ce.dart';

import '../models/app_settings.dart';
import '../models/emergency_contact.dart';
import '../util/time.dart';
import 'corruption.dart';
import 'storage_keys.dart';

/// What the startup snapshot reconciliation changed.
class SnapshotReconcileResult {
  const SnapshotReconcileResult({
    this.hadSnapshot = false,
    this.settingsRestored = false,
    this.contactsRestored = 0,
    this.prioritiesRenumbered = false,
  });

  final bool hadSnapshot;
  final bool settingsRestored;
  final int contactsRestored;
  final bool prioritiesRenumbered;

  bool get changed =>
      settingsRestored || contactsRestored > 0 || prioritiesRenumbered;

  @override
  String toString() => 'SnapshotReconcileResult('
      'hadSnapshot: $hadSnapshot, settingsRestored: $settingsRestored, '
      'contactsRestored: $contactsRestored, '
      'prioritiesRenumbered: $prioritiesRenumbered)';
}

/// Reconciles Hive settings/contacts with `emergency_snapshot.json` at start.
///
/// This is the Phase 3 safety net for Hive's *silent* crash recovery: Hive can
/// drop an incomplete trailing frame without making `openBox` throw, so the
/// corruption path in [AppDatabase] never runs. The snapshot is the native
/// emergency source, so missing records are restored from it.
///
/// Rules:
/// * settings are restored only when the singleton is missing;
/// * contacts are restored only when Hive has fewer active contacts than the
///   snapshot, and only missing ids are inserted (existing edits win);
/// * restored priorities are renumbered 1..N to avoid duplicates.
class SnapshotReconciler {
  SnapshotReconciler(this.directory);

  final String directory;

  Future<SnapshotReconcileResult> reconcile({
    required Box<AppSettings> settingsBox,
    required Box<EmergencyContact> contactsBox,
  }) async {
    final snapshot = await EmergencySnapshotReader(directory).read();
    if (snapshot == null) return const SnapshotReconcileResult();

    var settingsRestored = false;
    final snapshotSettings = EmergencySnapshotReader.settingsFrom(snapshot);
    if (snapshotSettings != null &&
        settingsBox.get(SettingsKeys.singleton) == null) {
      await settingsBox.put(SettingsKeys.singleton, snapshotSettings);
      settingsRestored = true;
    }

    final snapshotContacts = EmergencySnapshotReader.contactsFrom(snapshot);
    if (snapshotContacts.isEmpty) {
      return SnapshotReconcileResult(
        hadSnapshot: true,
        settingsRestored: settingsRestored,
      );
    }

    final activeCount = contactsBox.values
        .where((contact) => !contact.isDeleted && contact.isActive)
        .length;
    final existingIds = contactsBox.keys.whereType<String>().toSet();
    final missing = snapshotContacts
        .where((contact) => !existingIds.contains(contact.id))
        .toList();

    var contactsRestored = 0;
    var prioritiesRenumbered = false;
    if (activeCount < snapshotContacts.length && missing.isNotEmpty) {
      final now = nowMs();
      final restored = <String, EmergencyContact>{
        for (final contact in missing)
          contact.id: contact.copyWith(updatedAt: now),
      };
      await contactsBox.putAll(restored);
      contactsRestored = restored.length;

      final live = contactsBox.values
          .where((contact) => !contact.isDeleted)
          .toList()
        ..sort(_byPriority);
      final updates = <String, EmergencyContact>{};
      for (var index = 0; index < live.length; index++) {
        final contact = live[index];
        final priority = index + 1;
        if (contact.priority != priority) {
          updates[contact.id] =
              contact.copyWith(priority: priority, updatedAt: now);
        }
      }
      if (updates.isNotEmpty) {
        await contactsBox.putAll(updates);
        prioritiesRenumbered = true;
      }
    }

    return SnapshotReconcileResult(
      hadSnapshot: true,
      settingsRestored: settingsRestored,
      contactsRestored: contactsRestored,
      prioritiesRenumbered: prioritiesRenumbered,
    );
  }

  static int _byPriority(EmergencyContact a, EmergencyContact b) {
    final byPriority = a.priority.compareTo(b.priority);
    if (byPriority != 0) return byPriority;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    if (byCreated != 0) return byCreated;
    return a.id.compareTo(b.id);
  }
}
