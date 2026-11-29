# Implementation Notes

## Status

**Phase 1 — Local foundation: complete.** Work stopped here as requested; no
repositories, cloud, auth, sync or UI wiring were implemented.

Verified on 2026-11-29 with Flutter 3.44.8 / Dart 3.12.2:

- `flutter analyze` → **No issues found!**
- `flutter test` → **21/21 tests passed** (20 data tests + 1 existing widget test).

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

## Tests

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

## Deviations from the docs / prompt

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

## Not implemented in this phase (by design)

Repositories and streams, native snapshot writer/outbox ingestor, cleanup,
migration runner, log ring buffer, auth, Supabase, sync/restore, UI wiring, and
all sensor/GPS/SMS/AI/native code. No benchmark exists yet (Phase 4).

## Manual / environment checks

Nothing in Phase 1 requires a device, Supabase project or RLS check. The only
environment-specific item is the `hive_ce_flutter` native-assets issue above.
Re-run `flutter analyze` and `flutter test` on the target machine; if that
machine has MSVC, adding `hive_ce_flutter` later is safe.
