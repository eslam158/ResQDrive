# Data Layer Usage

How teammates call the local data layer. The public API is exported from
`package:risk_drive/data/data.dart`; never import `data/db/...` and never touch a
Hive `Box` directly.

```dart
import 'package:risk_drive/data/data.dart';

final local = await LocalData.open(); // once, during app start
```

`LocalData` exposes the repository interfaces. The concrete classes are
Hive-backed (`HiveSettingsRepository`, etc.) and are created for you. Tests and
tools can write fakes against the interfaces.

## SettingsRepository

`current` is synchronous and in-memory; use it on the emergency path.

```dart
final settings = local.settings.current;
final seconds = settings.safeCountdownSec; // clamped 5–30

await local.settings.update(
  (s) => s.copyWith(countdownSec: 15, soundEnabled: false),
);

local.settings.watch().listen((value) {
  // refresh the UI; the first event is the current value
});
```

## ContactsRepository

`activeOrdered()` and `all()` are synchronous. Writes return a `Result` for
user-input errors (invalid/duplicate phone, too many contacts).

```dart
final contacts = local.contacts.activeOrdered(); // sorted by priority

final added = await local.contacts.add('Mona', '01200000000');
if (added.isFailure) {
  showError(added.error!.message);
} else {
  await local.contacts.reorder([added.value.id, ...others]);
}
await local.contacts.remove(id); // soft delete
```

## TripRepository

`summary()` is synchronous and cheap enough for the History screen.

```dart
final trip = await local.trips.start(lat: 30.04, lng: 31.23);
await local.trips.checkpoint(trip.id, lat: 30.05, lng: 31.24, distanceM: 120);
await local.trips.end(trip.id);

final HistorySummary summary = local.trips.summary();
final trips = local.trips.all(); // newest first
```

## AccidentRepository

All state transitions are compare-and-set and return `false` when another
caller already moved the record.

```dart
final accident = await local.accidents.recordDetected(
  detection, // DetectionResult from the AI layer
  tripId: activeTripId,
  fix: gpsFix,
);

final started = await local.accidents.markCountdownStarted(accident.id, 10);
final triggered = await local.accidents.markAlertTriggered(
  accident.id,
  TriggerReason.countdownExpired,
);
if (!triggered) {
  // another caller already triggered it
}

local.accidents.watchAll().listen((accidents) { /* history UI */ });
```

## AlertRepository

Alert ids are deterministic, so creating/claiming twice is safe.
`claimForSending` has exactly one winner.

```dart
final alerts = await local.alerts.createForAccident(
  accident,
  local.contacts.activeOrdered(),
  message,
);

for (final alert in local.alerts.due(nowMs())) {
  if (!await local.alerts.claimForSending(alert.id)) continue;
  try {
    await sender.send(alert.phoneSnapshot, alert.message);
    await local.alerts.markSent(alert.id);
  } catch (error) {
    await local.alerts.markFailed(alert.id, code: 'SEND_FAILED');
  }
}

await local.alerts.markDelivered(alert.id);
await local.alerts.cancelPendingFor(accident.id);
```

## Auth and Sync (UI)

The UI receives `AuthRepository` and `SyncService` from app wiring
(`RiskDriveApp` / `AuthGate`). UI code imports
`features/auth/auth_repository.dart` and `features/sync/sync_service.dart`; it
must not import Supabase packages or `SupabaseRemote`.

```dart
// Auth
final user = auth.currentUser; // works offline from the stored session
final result = await auth.signIn(email, password);
if (result.isFailure) showError(result.error!.message);

auth.authChanges().listen((user) { /* gate the Home screen */ });
await auth.signOut();       // final push, stop monitoring, wipe local data
await auth.deleteAccount(); // server delete, then wipe local data

// Sync
sync.watchStatus().listen((status) { /* idle | syncing | offline | error */ });
sync.requestSync();                 // debounced, called after local writes
await sync.syncNow();               // push then pull; safe anytime
final restored = await sync.restoreFromCloud(); // new phone / empty DB
```

`LocalData.onLocalWrite` is already wired to `sync.requestSync()`. Do not call
sync from repositories or from the emergency path.

## Emergency rules (GPS/Emergency and Native)

1. **Writes are fire-and-forget.** The emergency code calls repository writes
   with `unawaited(...)` and sends the SMS without waiting for the database.
   A hanging or throwing Hive write must never delay the sender.
2. **Read contacts/settings only through the synchronous getters.**
   `local.contacts.activeOrdered()` and `local.settings.current` are in-memory.
   Do not `await` a stream or a future before sending.
3. **Never import Auth, Sync or Supabase** from the emergency or native code.
   Those layers can be offline, signed out or disposed; the emergency path must
   keep working.
4. **Recovery hand-off.** After `LocalData.runStartupTasks()` (or
   `local.recovery.run()`), use `RecoveryReport.awaitingInitialAlerts` for
   accidents that recovery moved to `alertTriggered` without initial alerts.
   Also call `local.accidents.triggeredWithoutInitialAlerts()` for accidents
   that were already in that state (for example after a restore). Create/send
   the first alerts for those ids; do not resend for accidents that already
   have initial alerts.
5. **Native files.**
   - Kotlin **reads** `emergency_snapshot.json` (written by Dart) for the
     countdown, message settings and active contacts.
   - Kotlin **writes** `native_outbox.jsonl` by opening the file in **append
     mode**, writing exactly **one complete line** ending in `\n`, and
     **closing** the file for every event. Never keep it open across events and
     never write a partial line; Dart ingests the file as one renamed batch.
   - Kotlin must not edit `emergency_snapshot.json` or call Dart repositories.

The native formats and the full event list are in
`docs/04_INTEGRATION_CONTRACTS.md` §6–§7.
