# Implementation Notes

## Status

**Phase 1 — Local foundation: complete.**
**Phase 2 — Local repositories: complete.**
**Phase 3 — Local reliability: complete, including the three required
hand-off fixes.**
**Phase 4 — Test report and benchmark tooling: complete.** Only docs/05 A/B/D
tests, `tool/benchmark.dart` and `docs/TEST_REPORT.md` were added. No cloud,
auth, sync, native, sensor, GPS, SMS, AI or UI wiring was implemented.

Verified on 2026-12-01 with Flutter 3.44.8 / Dart 3.12.2:

- Phase 1: `flutter analyze` → **No issues found!**;
  `flutter test` → **21/21 tests passed** (20 data tests + 1 widget test).
- Phase 2 (after adding repositories): `flutter analyze` → **No issues found!**;
  `flutter test` → **42/42 tests passed** (20 Phase 1 data tests + 21 new
  repository tests + 1 existing widget test). No existing test was modified.
- Phase 3 (after reliability services): `flutter analyze` → **No issues found!**;
  `flutter test` → **66/66 tests passed** (20 Phase 1 + 21 Phase 2 + 4 new
  follow-up tests + 20 new Phase 3 tests + 1 widget test). One existing Phase 2
  cooldown test was intentionally updated; see Phase 3 deviations.
- Phase 3 fixes + Phase 4 (final): `flutter analyze` → **No issues found!**;
  `flutter test` → **72/72 tests passed** (66 previous + 6 new tests). See
  `docs/TEST_REPORT.md` for the full ID table, the exact test edits and the
  benchmark numbers.

## What Phase 1 contains

### Dependencies (`pubspec.yaml`)

| Package | Version | Why |
|---|---|---|
| `hive_ce` | ^2.24.0 | local database |
| `path_provider` | ^2.1.6 | app documents directory for Hive |
| `path` | ^1.9.1 | cross-platform box/file paths |
| `uuid` | ^4.6.0 | UUIDv4/v7 ids |
| `hive_ce_generator` (dev) | ^1.11.2 | adapter generation |
| `build_runner` (dev) | ^2.15.1 | code generation |

`hive_ce_flutter` is intentionally **not** a dependency; see “Deviations”.

### Enums (`lib/data/enums/enums.dart`)

Every enum is stored by an explicit, append-only int `code`. Hive adapters use
the same numbers, so local rows and future cloud rows agree.

| typeId | Enum | Codes |
|---|---|---|
| 20 | `TripStatus` | 0 unknown, 1 active, 2 completed, 3 interrupted |
| 21 | `EventClass` | 0 unknown, 1 nearMiss, 2 crash, 3 manualSos |
| 22 | `Severity` | 0 unknown, 1 minor, 2 moderate, 3 severe |
| 23 | `DetectionSource` | 0 unknown, 1 aiCnn, 2 aiRf, 3 manualSos, 4 testButton |
| 24 | `LocationSource` | 0 none, 1 fresh, 2 lastKnown |
| 25 | `AccidentStatus` | 0 unknown, 1 loggedOnly, 2 detected, 3 countdown, 4 cancelled, 5 alertTriggered, 6 resolved, 7 expired |
| 26 | `TriggerReason` | 0 none, 1 countdownExpired, 2 immediatePolicy, 3 manualSos, 4 recoveryAfterRestart |
| 27 | `AlertSummary` | 0 none, 1 pending, 2 partial, 3 sent, 4 failed |
| 28 | `AlertChannel` | 0 unknown, 1 sms, 2 call, 3 internet |
| 29 | `AlertKind` | 1 initial, 2 cancellation, 3 update (no unknown by design) |
| 30 | `AlertStatus` | 0 unknown, 1 queued, 2 sending, 3 sentToCarrier, 4 delivered, 5 failed, 6 cancelled, 7 abandoned |
| 31 | `AlertPolicy` | 1 countdownAlways, 2 immediateOnHighConfidence |
| 32 | `LogLevel` | 1 info, 2 warning, 3 error |

`fromCode` always falls back to the documented safe value (`unknown`, or the
first real value where no `unknown` exists).

### Models (`lib/data/models/`)

TypeIds and field indices match `docs/03_DATA_MODELS.md` exactly:

- `AppSettings` (1, key `app_settings`) — 16 fields, `updatedAt` at index 15;
  no `emergencyContacts`.
- `EmergencyContact` (2, key `id`) — 10 fields, `updatedAt`/`deletedAt`.
- `Trip` (3, key UUIDv7) — 16 fields, `updatedAt`/`deletedAt`; SI units
  (`distanceM`, `maxSpeedMps`).
- `Accident` (4, key UUIDv7) — 28 fields, `referenceCode`, `updatedAt`,
  `deletedAt`; `referenceCodeFor()` derives the short SMS code.
- `EmergencyAlert` (5, deterministic key) — 19 fields; the key is
  `{accidentId}:{contactId}:{channelCode}:{kindCode}`; snapshot fields keep
  history readable after a contact is deleted.
- `LogEntry` (6, LazyBox) and `DebugWindow` (7, optional LazyBox).

All times are epoch-ms UTC ints. `copyWith` uses an `_unset` sentinel so nullable
fields can be explicitly cleared. There is **no** `pendingAlertsBox`.

### Database bootstrap (`lib/data/db/app_database.dart`)

- `AppDatabase.init()` opens the critical boxes **in parallel** before
  `runApp`: settings, contacts, accidents, alerts, meta.
- `openDeferredBoxes()` opens trips and the lazy log box after the first frame;
  `openDebugWindowsBox()` is opt-in.
- Corruption: on an open failure the box file and sidecars are renamed to
  `*.corrupt-<epochMs>`, an empty box is opened, and settings/contacts are
  rebuilt from `emergency_snapshot.json` when it exists. A memory-backed box is
  the last-resort fallback so the app always starts.
- Bootstrap writes `installId`, `schemaVersion` and `cleanShutdown=false`;
  `close(clean: true)` sets `cleanShutdown=true`.
- Compaction runs after more than 20 deleted frames.
- Boxes are exposed only through accessors used inside `lib/data/`; the future
  public barrel will not export them.

### Meta (`lib/data/db/meta_store.dart`)

Typed access to all `docs/03` keys: `schemaVersion`, `installId`,
`activeTripId`, `lastCleanupAt`, `cleanShutdown`, `nativeOutboxCursor`, plus the
sync keys `ownerUserId`, `lastPushAtMs` (table → int), `lastPullCursor`
(table → ISO string), `lastFullRestoreAt`, `lastSyncOkAt`, and
`clearSyncState()` for sign-out/account switch.

### Utilities (`lib/data/util/`, `lib/data/db/serial_queue.dart`)

- `IdGenerator`: UUIDv4 for contacts, monotonic UUIDv7 for time-ordered rows
  (12-bit sequence inside `rand_a` guarantees same-millisecond ordering),
  deterministic alert keys, 4-character reference codes.
- `PhoneNormalizer`: Egyptian `01x…` / `+20…` / `0020…` / spaces / dashes /
  Arabic-Indic digits → `+201x…`; rejects non-Egyptian and malformed numbers.
  Exceptions never include the raw number.
- `SerialQueue`: FIFO, one task at a time; a failing task reaches its caller but
  never breaks the chain.
- `Backoff`: alerts 10 s doubling, capped at 5 min, +0–20 % jitter, exhausted
  after 8 attempts or 60 min; sync 30 s doubling, capped at 15 min.
- `nowMs()`: epoch milliseconds (already UTC-based).

### Generated files

`lib/data/enums/enums.g.dart`, `lib/data/models/*.g.dart`, and
`lib/hive_registrar.g.dart` are committed. `hive_registrar.g.dart` is not used
because adapters are registered manually (see below); it is kept because it is a
normal build_runner output.

## Phase 1 tests

`test/data/phase1_test.dart` (20 tests):

- enum codes match docs/03 and `fromCode` fallbacks are safe;
- Egyptian phone normalization (valid, invalid, Arabic-Indic digits);
- UUIDv4 shape, UUIDv7 uniqueness + chronological sort, alert key/reference code;
- `SerialQueue` ordering, single-flight and failure isolation;
- alert/sync backoff windows and exhaustion;
- adapter round-trips for all seven models, including sync fields;
- critical-box open + meta bootstrap + clean-shutdown flag;
- corrupt-box quarantine and restart;
- settings/contacts rebuild from `emergency_snapshot.json`;
- deferred boxes (trips/log) open after critical boxes.

`test/widget_test.dart` (1 test): the existing “app loads” smoke test.

Commands:

```powershell
flutter analyze
flutter test
```

## Phase 1 deviations from the docs / prompt

1. **`hive_ce_flutter` is not used.** Version 2.6.0 ships a `hook/build.dart`
   that compiles a native `crc32.c` code asset on Windows via
   `native_toolchain_c`, which requires MSVC. On a machine without the C
   toolchain, dependency resolution/`flutter test` fails before any test runs.
   `hive_ce` itself has no such hook. The app therefore calls
   `Hive.init(dir)` instead of `Hive.initFlutter(dir)`, with `dir` from
   `getApplicationSupportDirectory()` (Android `filesDir`, the location the
   native side reads `emergency_snapshot.json` from per docs/04 §6). This only
   skips the optional Flutter `Color`/`TimeOfDay` adapters, which this app does
   not store. The on-disk Hive format is unchanged. `hive_ce_flutter` can be
   added later once the build environment has a C compiler.
2. **Explicit `@HiveType` + `@HiveField` instead of `@GenerateAdapters`.**
   This locks the exact docs/03 field indices and the explicit enum int codes
   (for example `AlertKind` = 1/2/3) instead of relying on generator inference.
3. **Adapters are registered manually** in `AppDatabase.registerAdapters()`
   with a generic `register<T>(TypeAdapter<T>)` helper. Registering through a
   `TypeAdapter<dynamic>` list erases the generic type and makes Hive use the
   first adapter for every value (this bug was found and fixed during Phase 1).
4. **Box accessors on `AppDatabase` are public but library-internal by
   convention.** Phase 2 repositories live in sibling files and need typed
   boxes. They are not exported from a public barrel, so UI/emergency code
   cannot reach a `Box`. Dart has no “library-private but sibling-visible”
   modifier; `package:meta`'s `@internal` is advisory only.
5. **Snapshot restore is implemented now**, in Phase 1, so corruption recovery
   already rebuilds settings/contacts. The native snapshot *writer* remains
   Phase 3 work.
6. **Corruption test strategy.** Hive's default crash recovery silently
   truncates an incomplete *trailing* frame, so truncating a file is not a
   reliable “box fails to open” simulation. Tests flip a byte inside the first
   complete frame, which breaks its CRC and makes `openBox` throw — the exact
   path that triggers quarantine. `crashRecovery` remains enabled in production
   so a process killed mid-write keeps all complete frames.
7. **Widget test string fixed.** The existing UI renders `مرحباً 👋` (alef then
   fathatan), while the old test expected `مرحبًا 👋` (fathatan then alef).
   Only the test expectation was changed; no UI text was touched.
8. **`meta` was removed from direct dependencies** after `@internal` was
   dropped; `hive_ce` already depends on it transitively.

## Not implemented in Phase 1 (by design)

Repositories and streams, native snapshot writer/outbox ingestor, cleanup,
migration runner, log ring buffer, auth, Supabase, sync/restore, UI wiring, and
all sensor/GPS/SMS/AI/native code. No benchmark exists yet (Phase 4).

## Phase 1 manual / environment checks

Nothing in Phase 1 requires a device, Supabase project or RLS check. The only
environment-specific item is the `hive_ce_flutter` native-assets issue above.
Re-run `flutter analyze` and `flutter test` on the target machine; if that
machine has MSVC, adding `hive_ce_flutter` later is safe.

---

## Phase 2 — Local repositories

Phase 2 adds the repository layer only. The public entry point is
`package:risk_drive/data/data.dart`; `AppDatabase` and every `Box` getter stay
internal. No cloud/auth/sync/native/sensor/GPS/SMS/AI code and no UI wiring was
added.

### Files added

| File | Responsibility |
|---|---|
| `lib/data/util/result.dart` | `Result<T>`, `ResultError`, `ResultErrorCode` for validation failures |
| `lib/data/repositories/contracts.dart` | `GpsFix`, `DetectionResult`, `HistorySummary` input/output contracts |
| `lib/data/repositories/settings_repository.dart` | singleton settings, synchronous `current`, defaults, clamping |
| `lib/data/repositories/contacts_repository.dart` | add/update/remove/reorder, E.164 uniqueness, priorities, soft delete |
| `lib/data/repositories/trip_repository.dart` | start/checkpoint/end, active-trip meta, recent stream, history summary |
| `lib/data/repositories/accident_repository.dart` | state machine, compare-and-set transitions, cooldown merge, location update |
| `lib/data/repositories/alert_repository.dart` | deterministic alert creation, send claim, status transitions, retry/backoff, due queue, summary |
| `lib/data/repositories/local_data.dart` | opens Hive, owns all repositories, closes/flushes/clears |
| `lib/data/data.dart` | public barrel; does **not** export `db/app_database.dart` |
| `test/data/repositories_test.dart` | 21 Phase 2 tests |

### Public API

- `LocalData.open({String? directory, bool openDeferred = true})` opens the
  critical boxes, optionally the trips/log boxes, and calls
  `SettingsRepository.ensureDefaults()`.
- `LocalData` exposes `settings`, `contacts`, `trips`, `accidents`, `alerts`,
  `openDeferredBoxes()`, `flush()`, `close()`, `clearAllData()`,
  `recoveredBoxNames` and `hadRecovery`.
- Every repository serializes writes through one `SerialQueue`, refreshes
  `updatedAt` on every write, and hides `deletedAt != null` from reads.
- `ContactsRepository.activeOrdered()` and `SettingsRepository.current` remain
  synchronous and in-memory for the emergency path.

### Behaviour details

**Settings.** `current` falls back to defaults if the singleton is missing.
`update` clamps `countdownSec` to 5–30 and both thresholds to 0.0–1.0.

**Contacts.** Phones are normalized to E.164 and must be unique among
non-deleted contacts. Names are trimmed and limited to 60 characters. Active
contacts are capped at 5. Priorities are kept unique 1..N across all non-deleted
contacts; `reorder` applies the provided ids first and then the remaining
contacts in their existing order. `remove` is a soft delete followed by
renumbering. `update` never changes priority.

**Trips.** `checkpoint(distanceM:)` treats the value as distance since the
previous checkpoint and adds it to the trip total; `maxSpeedMps` keeps the
maximum. `end` preserves `interrupted` and clears the active-trip meta key.
`summary()` counts non-deleted trips and crash-like accidents.

**Accidents.** A near miss is stored as `loggedOnly` and never alerts. Crash/SOS
starts at `detected`; `markCountdownStarted`, `cancel` and `markAlertTriggered`
are compare-and-set and return `false` when another caller already moved the
record. `markAlertTriggered` wins exactly once even under concurrency. A second
crash-like detection within 60 s merges into the newest open accident for the
same `tripId`; two detections that both have `tripId == null` also merge, while
a null trip never matches a non-null one. `updateLocation` fills/refreshes the
GPS snapshot.

**Alerts.** `createForAccident` creates only SMS/initial alerts, one per active
contact, using deterministic keys, in one `putAll`; existing keys are skipped,
so a second call creates nothing. `claimForSending` is a compare-and-set with
exactly one winner and abandons alerts that are older than 60 minutes or have no
retries left. `markFailed` is accepted only from `sending`, increments
`retryCount`, and schedules `nextRetryAt` with the alert backoff; exhaustion
sets `abandoned`. `markSent` records `sentToCarrier`, `markDelivered` records a
delivery report, and `cancelPendingFor` cancels queued/sending/failed alerts.
`due(now)` returns queued alerts plus failed alerts whose backoff elapsed.
`refreshAlertSummary` (also called after every alert write) maps alerts to
`none`/`pending`/`partial`/`sent`/`failed` on the accident. There is still no
`pendingAlertsBox`.

### Tests and results

`test/data/repositories_test.dart` (21 tests) covers:

- settings defaults, clamping and `updatedAt`;
- contact normalization, duplicate rejection, invalid name/phone, max 5 active,
  reorder 1..N, soft delete/renumber and update;
- trip start/checkpoint/end, active-trip meta and history summary;
- near-miss `loggedOnly`, countdown/trigger CAS (20 concurrent trigger calls →
  exactly one `true`), cancel rules, 60 s cooldown merge and location update;
- alert determinism/idempotency, 20 concurrent claims → exactly one winner,
  sent/delivered transitions, retry scheduling and `due()`, max-retry
  abandonment, `cancelPendingFor`, summary transitions and `watchForAccident`;
- `LocalData` opening every repository and creating default settings.

Commands run from the repository root (Flutter is installed at
`H:\Coding\SDKs\flutter_windows_3.44.8-stable\flutter\bin\flutter.bat` on this
machine):

```powershell
flutter analyze
flutter test
```

Results:

- `flutter analyze` → **No issues found!**
- `flutter test` → **42/42 tests passed** (20 Phase 1 data tests + 21 Phase 2
  repository tests + 1 existing widget test).

No existing test was changed in Phase 2. `test/data/phase1_test.dart` and
`test/widget_test.dart` are untouched by this phase.

### Phase 2 decisions / deviations

1. **Concrete repository classes, not abstract interfaces.** `docs/04` shows the
   API as abstract classes. The Phase 2 classes are concrete but expose the same
   methods (plus a few read helpers). No abstract layer was added, so there is
   only one implementation to keep in sync.
2. **`Result<T>` is local to `lib/data/util/result.dart`.** Repositories return
   failures for user input errors; programming errors (unknown id in a write)
   still throw. `Result<void>.ok()` represents a successful void write.
3. **`LocalData.open` opens deferred boxes by default.** Trips are part of the
   Phase 2 public API, so the default is usable. Phase 3's app bootstrap can
   pass `openDeferred: false` and call `openDeferredBoxes()` after the first
   frame to follow the performance rule in `docs/01 §13`.
4. **Contact priorities span all non-deleted contacts**, including inactive
   ones, so reactivating a contact cannot collide with another priority.
5. **`reorder` appends ids that were not listed**, in their existing priority
   order, and rewrites unique priorities 1..N.
6. **`checkpoint(distanceM:)` is incremental** (distance since the previous
   checkpoint), matching how the GPS layer should report it.
7. **Cooldown originally required a non-null `tripId`; Phase 3 fixed it.**
   Phase 2 kept two null-trip impacts separate. Phase 3 merges them when both
   sides have `tripId == null` (a null and a non-null trip still never merge),
   because without a trip there is still only one open accident inside the 60 s
   window. The Phase 2 test was renamed from “cooldown merges repeat impacts on
   the same trip only” to “cooldown merges same-trip and null-trip repeat
   impacts”, and its null-trip expectation changed from two separate accidents
   to one merged accident with `repeatCount == 1`. This is the only existing
   test changed in Phase 3.
8. **Alert summary for a cancelled accident is `none`** when every alert was
   cancelled; `failed` is reserved for abandoned delivery. `partial` means at
   least one success and at least one non-success.
9. **`markFailed` only accepts `sending`** to prevent a duplicated failure
   callback from inflating `retryCount`. `claimForSending` abandons stale alerts
   instead of sending them after the 60-minute limit.
10. **`AlertRepository` accepts an optional `Backoff`** for deterministic tests;
    production uses `Backoff.alerts`.
11. **No public cascade-delete API was added.** `docs/01` describes
    accident → alerts cascade. Phase 3's `CleanupService` performs that cascade
    internally for eligible cancelled/near-miss accidents, but there is still no
    user-facing accident delete method.

## Phase 3 requirement (implemented)

Hive's crash recovery can silently drop an incomplete trailing frame **without
making `openBox` throw**. The Phase 1 corruption path only rebuilds
settings/contacts when opening a box fails, so it cannot see this case.

Phase 3 therefore reconciles at startup:

1. Read `emergency_snapshot.json` from the app support directory.
2. Compare the snapshot's active contacts and settings with Hive.
3. If Hive has fewer contacts than the snapshot (or the settings record is
   missing/older in a way that indicates loss), restore the missing
   contacts/settings from the snapshot before the emergency path runs.
4. Keep the existing corrupt-box quarantine/restore path as the second layer.

Implemented by `lib/data/db/snapshot_reconciler.dart` and called from
`AppDatabase.init()` after migrations and before any repository is constructed.

---

## Phase 3 — Local reliability

Phase 3 adds only the reliability services listed below. The public entry point
is still `package:risk_drive/data/data.dart`; `AppDatabase` and every `Box`
getter remain internal. No cloud/auth/sync/native/sensor/GPS/SMS/AI code and no
UI wiring was added.

### Files added / changed

| File | Responsibility |
|---|---|
| `lib/data/db/snapshot_reconciler.dart` | startup Hive ↔ `emergency_snapshot.json` reconcile (silent trailing-frame loss) |
| `lib/data/services/log_repository.dart` | LazyBox diagnostic log ring buffer (500 / 14 days) |
| `lib/data/services/native_snapshot_writer.dart` | atomic `.tmp` → `emergency_snapshot.json` writer (docs/04 §6); delete-before-rename only on Windows |
| `lib/data/services/native_outbox_ingestor.dart` | atomic rename hand-off (`native_outbox.jsonl` → `.processing`), idempotent event handling, malformed-line logging |
| `lib/data/services/recovery_service.dart` | interrupted trips, countdown failover, `sending` alert recovery, summary refresh, `awaitingInitialAlerts` hand-off |
| `lib/data/services/cleanup_service.dart` | local retention rules and cascade cleanup |
| `lib/data/services/migration_runner.dart` | sequential migrations, `.hive` backup, keep-on-failure |
| `lib/data/db/app_database.dart` | runs migrations + snapshot reconcile, exposes deferred-box state, records results |
| `lib/data/repositories/settings_repository.dart` | optional `onChanged` callback after every settings write |
| `lib/data/repositories/contacts_repository.dart` | optional `onChanged` callback after add/update/remove/reorder |
| `lib/data/repositories/accident_repository.dart` | `triggeredWithoutInitialAlerts()` hand-off query |
| `lib/data/repositories/local_data.dart` | owns the new services; wires the snapshot writer to repository writes; runs outbox/recovery after deferred boxes open |
| `lib/data/data.dart` | exports the services, still **not** `AppDatabase` |
| `test/data/repositories_followup_test.dart` | 4 follow-up alert tests |
| `test/data/phase3_test.dart` | 24 Phase 3 / fix tests |
| `test/data/phase4_test.dart` | 2 Phase 4 D non-blocking contract tests |

### Behaviour details

**Logs.** `LogRepository.add` is a no-op while the lazy log box is closed, so
logging can never break the emergency path. Entries are trimmed to the newest
500 immediately; `trim()` also drops entries older than 14 days. Logs are
device-only and never synced.

**Snapshot writer.** Writes `{version: 1, writtenAt, settings, contacts}` with
only active, non-deleted contacts sorted by priority. The payload goes to
`emergency_snapshot.json.tmp` first and is renamed over the real file. Only on
Windows (where rename-over-existing can fail) is the old file deleted before the
retry; on POSIX the rename stays atomic. `LocalData` wires
`SettingsRepository.onChanged` and `ContactsRepository.onChanged`, so every
add/update/remove/reorder/settings update schedules an immediate rewrite
(debounce 0) with `unawaited(...)`. The repository write path never waits for
the file, failures are logged with the `snapshot` tag, and `LocalData.close()`
drains the last scheduled write before closing Hive.

**Outbox ingestor.** The hand-off is an atomic rename, not a byte cursor. If
`native_outbox.processing` exists at start, it is applied and deleted first.
Then `native_outbox.jsonl` is renamed to `native_outbox.processing`, the batch
is read, every line is applied through the repositories, and the file is
deleted. Kotlin must open the file in append mode, write exactly one complete
line, and close it for every event. There is no length check, cursor or
truncation. Events: `accident_detected`, `countdown_started`,
`countdown_cancelled`, `alert_sent`, `alert_failed` (plus `alert_delivered` for
forward compatibility). Replays are harmless because accident ids and alert
keys are deterministic and every repository transition is a compare-and-set.

**Recovery.** Runs after outbox ingest. Active trips become `interrupted` with
`endedAt = lastCheckpointAt`. `detected`/`countdown` accidents younger than
10 minutes move to `alertTriggered` with `recoveryAfterRestart`; older ones
become `expired`. Alerts left in `sending` are queued once with
`RESENT_AFTER_CRASH`; a second crash while still sending abandons them. Accident
summaries are refreshed and a recovery log line is written.
`RecoveryReport.awaitingInitialAlerts` lists the ids moved to `alertTriggered`
by this pass that still have no initial alert, so the emergency layer knows
exactly which accidents need their first send.

**Cleanup.** Near misses: 90 days, max 500. Cancelled accidents: 365 days.
Trips without an accident: 180 days (a trip with any accident is pinned; active
trips are never touched). Logs: 500 / 14 days. Debug windows: 20 / 7 days.
Pending alerts are never deleted, nor are their accidents. The whole pass is
skipped while an active accident still has pending alerts. Crash/SOS history is
permanent. `lastCleanupAt` is updated; large delete sets are compacted.

**Migrations.** `MigrationRunner` reads `schemaVersion`, refuses downgrades,
baselines a fresh v0 install, and for a real upgrade copies every `.hive` /
`.hivec` file into `migration_backup_v<from>_<timestamp>` after
`Hive.flush()`. Steps run sequentially and each successful step advances the
version. On success the backup is removed; on failure it is kept and the app
continues in safe mode at the last successful version. Windows file-locking
falls back from `File.copy` to read-bytes/write-bytes.

**Startup wiring.** `AppDatabase.init()` runs migrations and snapshot reconcile
before any repository exists. `LocalData.open(openDeferred: true)` then ingests
the outbox and runs recovery; with `openDeferred: false`, `openDeferredBoxes()`
does the same after the first frame. Cleanup is exposed but not auto-scheduled,
so the UI can run it after the first frame as docs/01 §12 requires.

### Phase 3 deviations / notes

1. **Windows-only delete-before-rename.** POSIX rename-over-existing is atomic;
   Windows can fail it. Only `Platform.isWindows` deletes the old snapshot and
   retries the rename, leaving a very short window. The native reader is
   defensive and keeps the last complete snapshot.
2. **Outbox rename hand-off replaces the cursor/truncate design.** Dart renames
   `native_outbox.jsonl` → `native_outbox.processing`, applies the batch, then
   deletes it; a leftover `.processing` file is applied first on the next start.
   Kotlin must write one complete line per event and close the file each time.
   This removes the append-vs-truncate race. `meta.nativeOutboxCursor` remains in
   the meta store for schema compatibility but is no longer read by ingestion.
3. **Event-id dedupe is by deterministic effects, not a persisted event-id
   list.** A normal pass consumes the file, so replay is rare; if the file is
   recreated with old lines, deterministic accident ids/alert keys and CAS
   transitions keep it idempotent. No new meta key was added.
4. **Recovery hand-off is explicit.** `RecoveryReport.awaitingInitialAlerts`
   contains only accidents moved to `alertTriggered` by this pass that still
   have no non-deleted initial alert. Recovery does not create alert rows;
   creating/sending stays in the emergency layer.
5. **Cleanup is not auto-run.** It is constructed and exposed by `LocalData` but
   scheduled by the app after the first frame/trip end, per docs/01 §12.
6. **No public accident delete API.** Cleanup cascades accident → terminal
   alerts internally; user-initiated deletion remains future work.
7. **Snapshot reconcile is conservative and respects tombstones.** Settings are
   restored only when the singleton is missing (never overwritten based on an
   older timestamp). Contacts are restored only by missing id when Hive has fewer
   active contacts than the snapshot. A contact id that exists locally with
   `deletedAt != null` is never restored or reactivated.
8. **Test changes are documented.** The Phase 2 cooldown test was renamed and
   its null-trip expectation updated for the Phase 3 merge fix. The three
   cursor/truncate outbox tests were updated for the rename hand-off. The exact
   changes are listed in `docs/TEST_REPORT.md`.

### Test-ID coverage (docs/05 sections A and B)

`flutter test` is a unit suite (Hive in a temp directory). “Covered” means an
automated test asserts the documented behaviour; “Partial” means the automated
part is covered but a device/integration part is not.

| ID | Covering test file / test name | Status |
|---|---|---|
| U1 | `test/data/repositories_test.dart`: settings defaults/clamping; contact add/update/remove/reorder; trip start/checkpoint/end; accident transitions; alert create/claim/sent/failed | Covered |
| U2 | `test/data/phase1_test.dart`: “normalizes Egyptian local and international formats”, “rejects invalid numbers”; `repositories_test.dart`: “add normalizes phone, assigns priorities and rejects duplicates” | Covered |
| U3 | `test/data/repositories_test.dart`: “add normalizes phone, assigns priorities and rejects duplicates” | Covered |
| U4 | `test/data/repositories_test.dart`: “reorder rewrites unique priorities 1..N” | Covered |
| U5 | `test/data/repositories_test.dart`: “near miss is stored as loggedOnly and never alerts”, “countdown and alertTriggered are compare-and-set”, “cancel works only before the alert is triggered”, “only an alertTriggered accident can be resolved” | Covered |
| U6 | `test/data/repositories_test.dart`: “countdown and alertTriggered are compare-and-set” (20 concurrent triggers → exactly one `true`) | Covered |
| U7 | `test/data/repositories_test.dart`: “cancel works only before the alert is triggered” | Covered |
| U8 | `test/data/repositories_test.dart`: “createForAccident is deterministic and idempotent” | Covered |
| U9 | `test/data/repositories_test.dart`: “claimForSending has exactly one winner” (20 concurrent claims) | Covered |
| U10 | `test/data/phase1_test.dart`: “alerts double, cap at 5 minutes and add bounded jitter”, “exhausts after max attempts or 60 minutes”; `repositories_test.dart`: “failure schedules a retry and due() respects nextRetryAt”, “retries stop at maxRetries and become abandoned” | Covered |
| U11 | `test/data/phase3_test.dart`: “deletes eligible accidents and cascades terminal alerts only” (accident → terminal alerts); `test/data/repositories_followup_test.dart`: “keeps the initial snapshot after the contact is deleted” (contact delete keeps alert snapshots) | Covered (cleanup cascade; no public delete API) |
| U12 | `test/data/repositories_test.dart`: “cooldown merges same-trip and null-trip repeat impacts” | Covered |
| U13 | `test/data/phase3_test.dart`: “deletes eligible accidents and cascades terminal alerts only”, “keeps trips with accidents, active trips and pending emergencies”, “trims debug windows to the newest 20 / 7 days” | Covered |
| U14 | `test/data/phase3_test.dart`: “U14: UUIDv7 box keys iterate in chronological order”; `phase1_test.dart`: “v7 is time ordered, unique and version 7” | Covered |
| U15 | `test/data/phase1_test.dart`: “every code matches the documented stable int” | Covered |
| R1 | `test/data/phase3_test.dart`: “R1/R2: a crash between create and markSent resumes without duplicates” (simulated close/reopen, not a real process kill) | Covered (simulated) |
| R2 | `test/data/phase3_test.dart`: “R1/R2: a crash between create and markSent resumes without duplicates”, “resends a sending alert once, then abandons it on a second crash” | Covered |
| R3 | `test/data/phase3_test.dart`: “interrupts active trips and fails over countdown accidents” (fresh → triggered, 11 min → expired) | Covered |
| R4 | `test/data/phase3_test.dart`: “interrupts active trips and fails over countdown accidents” (`endedAt == lastCheckpointAt`) | Covered |
| R5 | `test/data/phase1_test.dart`: “recreates a corrupt box and keeps starting”, “rebuilds settings and contacts from the emergency snapshot”; `phase3_test.dart`: “restores missing settings and contacts at startup”, “keeps an existing settings record and does not duplicate contacts” (silent trailing-frame loss), “never restores a contact id that has a local tombstone”, “R5: a quarantined box is recorded in the diagnostic log” | Covered (the log entry is written after the lazy log box opens) |
| R6 | `test/data/phase3_test.dart`: “applies accident, countdown, alert sent and alert failed events”, “replaying the same accident event does not duplicate it”, “skips malformed lines and consumes the whole renamed batch”, “processes a leftover .processing batch before the live file” | Covered |
| R7 | `test/data/phase3_test.dart`: “migrates v1 to v2 and removes the backup on success”, “keeps the backup and the old version when a step fails”, “refuses a downgrade and baselines a fresh install” | Covered |

### Phase 3 hand-off fix coverage

| Fix | Covering tests |
|---|---|
| Recovery hand-off | `phase3_test.dart`: “interrupts active trips and fails over countdown accidents” (`awaitingInitialAlerts == [fresh.id]`), “does not hand off an accident that already has initial alerts”, “triggeredWithoutInitialAlerts ignores non-initial alerts” |
| Outbox rename hand-off | `phase3_test.dart`: “applies accident, countdown, alert sent and alert failed events”, “replaying the same accident event does not duplicate it”, “skips malformed lines and consumes the whole renamed batch”, “processes a leftover .processing batch before the live file” |
| Snapshot writer wiring + tombstones | `phase3_test.dart`: “rewrites the native snapshot after every contacts/settings write” (add/update/reorder/settings/remove), “never restores a contact id that has a local tombstone” |

Real-device, integration-kill and performance rows (docs/05 sections C–H) were
not run in Phase 3. Phase 4 adds the section D tests and the section C
benchmark tool; see below and `docs/TEST_REPORT.md`.

---

## Phase 4 — Test report and benchmark tooling

Phase 4 adds only tests, the benchmark tool and the report. No production
behaviour was added beyond the three Phase 3 fixes above.

### Section D — emergency-path non-blocking contract

`test/data/phase4_test.dart` (2 tests) mirrors the documented emergency flow:
read `SettingsRepository.current` / `ContactsRepository.activeOrdered()`
synchronously, call the fake sender immediately, then fire the database write
with `unawaited(...)`.

- **Hanging database:** the fake alert store returns a future that never
  completes. The sender is still called (both contacts, in priority order), the
  write is still pending, and the whole trigger takes < 1 s.
- **Throwing database:** the fake store throws `StateError('database
  unavailable')`. The sender is still called immediately and the failure is
  written to `LogRepository` with the `emergency` tag and `LogLevel.error`.

These are contract tests, not an end-to-end SMS test: the real
emergency/SMS module does not exist in this phase's scope. They prove the
database layer does not block the documented sender call.

### Section C — benchmark tool

`tool/benchmark.dart` prints min/median/p95/max for the docs/05 C operations.
Run it with:

```powershell
<flutter-sdk>\bin\flutter.bat test tool\benchmark.dart
```

It runs as a Flutter test because the data layer imports Flutter packages
(`path_provider`) and cannot load in the plain Dart VM. It uses explicit temp
directories and never touches app data.

**The numbers below were measured on a Windows 11 PC and are NOT
representative of a phone.** They must be re-run on a real low-end Android
device in profile mode before the docs/05 targets are accepted.

| Operation | n | min ms | median ms | p95 ms | max ms |
|---|---:|---:|---:|---:|---:|
| Open critical boxes (cold start) | 5 | 15.957 | 16.654 | 18.886 | 18.886 |
| `recordDetected` write | 100 | 0.315 | 0.421 | 0.672 | 1.205 |
| `createForAccident` for 5 contacts | 50 | 0.505 | 0.701 | 5.764 | 10.883 |
| `activeOrdered()` read | 10 000 | 0.001 | 0.002 | 0.005 | 1.803 |
| History query (50 trips) | 50 | 0.057 | 0.063 | 0.139 | 0.164 |
| 10 000 trips: cold open (with trips box) | 3 | 45.797 | 46.950 | 68.754 | 68.754 |
| 10 000 trips: `summary()` | 20 | 1.329 | 1.742 | 4.337 | 5.957 |

Seeding 10 000 trips took 69.4 ms; `summary()` returned `tripCount=10000`.

### Final verification

- `flutter analyze` → **No issues found!**
- `flutter test` → **72/72 tests passed**.
- `flutter test tool/benchmark.dart` → **1/1 passed** (prints the table above).

The complete docs/05 A/B/D result table, the exact test edits and the benchmark
caveat are in `docs/TEST_REPORT.md`.

### Phase 8/9 notes

- The snapshot writer test now awaits `LocalData.flush()` instead of polling
  the file; see `docs/TEST_REPORT.md` item 6.
- Theme/language are persisted in `AppSettings` (`isDarkMode`, `languageCode`)
  through `SettingsRepository`; the countdown reads `safeCountdownSec` and
  History reads `TripRepository.summary()`.
- `android:allowBackup="false"` is set in
  `android/app/src/main/AndroidManifest.xml`; `INTERNET` is unchanged.
- **Before release:** change the Android `applicationId` from the template
  value in `android/app/build.gradle(.kts)`. This was deliberately not changed
  in Phase 9.
- Repository interfaces (`SettingsRepository`, `ContactsRepository`,
  `TripRepository`, `AccidentRepository`, `AlertRepository`) live in
  `lib/data/repositories/` and are exported by `lib/data/data.dart`. The
  concrete classes are `Hive*Repository`; the old `Repository(db)` constructors
  still work through factory redirects, so no test or tool call site changed.

