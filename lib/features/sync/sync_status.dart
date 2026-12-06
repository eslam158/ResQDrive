/// Sync state shown in the account screen and used by tests.
enum SyncState { idle, syncing, offline, error }

/// Immutable snapshot of the sync engine state (docs/04 §8).
class SyncStatus {
  const SyncStatus({
    this.state = SyncState.idle,
    this.lastSyncedAt,
    this.pendingCount = 0,
    this.message,
  });

  final SyncState state;

  /// Epoch ms of the last successful sync, or `null` if never synced.
  final int? lastSyncedAt;

  /// Rows newer than their per-table push watermark.
  final int pendingCount;

  /// Short, non-sensitive diagnostic (never tokens/phones/coordinates).
  final String? message;

  SyncStatus copyWith({
    SyncState? state,
    int? lastSyncedAt,
    int? pendingCount,
    String? message,
  }) =>
      SyncStatus(
        state: state ?? this.state,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        pendingCount: pendingCount ?? this.pendingCount,
        message: message ?? this.message,
      );
}

/// Progress of a full restore (docs/06 §6).
class RestoreProgress {
  const RestoreProgress({
    required this.phase,
    this.restored = 0,
    this.total,
    this.done = false,
  });

  /// `settings`, `contacts`, `snapshot`, `accidents`, `alerts`, `trips`, `done`.
  final String phase;
  final int restored;
  final int? total;
  final bool done;

  double? get fraction {
    final knownTotal = total;
    if (knownTotal == null || knownTotal == 0) return null;
    return (restored / knownTotal).clamp(0, 1);
  }
}

/// Result of [SyncService.restoreFromCloud].
class RestoreResult {
  const RestoreResult({
    this.settings = 0,
    this.contacts = 0,
    this.accidents = 0,
    this.alerts = 0,
    this.trips = 0,
    this.unavailable = false,
    this.deferred = false,
    this.error,
  });

  final int settings;
  final int contacts;
  final int accidents;
  final int alerts;
  final int trips;

  /// No session / no configured Supabase project.
  final bool unavailable;

  /// Restore did not start: an emergency was active, or the deferred history
  /// boxes were not open yet.
  final bool deferred;
  /// Non-null when the restore failed; data may be partially restored.
  final Object? error;

  int get totalRestored => settings + contacts + accidents + alerts + trips;

  bool get isSuccess => !unavailable && !deferred && error == null;
}
