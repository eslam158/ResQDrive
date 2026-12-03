# Test Report — Local Database Module

Date: **2026-12-03**
Scope: Phase 4 (sections **A**, **B**, **D**, section **C** benchmark) plus the
Phase 7 cloud/sync and account work (section **F**). Section **G** is a manual
real-device/Supabase checklist and is documented but **not executed** here.

## Environment

| Item | Value |
|---|---|
| OS | Windows 11 Pro 10.0 (Build 26200), 16 logical CPUs |
| Flutter | 3.44.8 (stable) |
| Dart | 3.12.2 |
| Test mode | `flutter test` (JIT/debug), Hive in per-test temp directories |
| Benchmark mode | `flutter test tool/benchmark.dart` on a desktop PC |

## Result summary

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found!** |
| `flutter test` | **98/98 passed** |
| `flutter test tool/benchmark.dart` | **1/1 passed** (prints the section C table) |

Test composition: 20 Phase 1 + 21 Phase 2 + 4 follow-up + 24 Phase 3/fix +
2 Phase 4 D + 11 Phase 7 sync + 11 auth repository + 4 Phase 6/7 auth gate +
1 widget = **98**.

## A. Unit tests (`flutter test`)

All rows pass. “Covered” means an automated test asserts the documented
behaviour.

| ID | Covering test | Result |
|---|---|---|
| U1 | `repositories_test.dart`: settings defaults/clamping; contact add/update/remove/reorder; trip start/checkpoint/end; accident transitions; alert create/claim/sent/failed | Pass |
| U2 | `phase1_test.dart`: “normalizes Egyptian local and international formats”, “rejects invalid numbers”; `repositories_test.dart`: “add normalizes phone, assigns priorities and rejects duplicates” | Pass |
| U3 | `repositories_test.dart`: “add normalizes phone, assigns priorities and rejects duplicates” | Pass |
| U4 | `repositories_test.dart`: “reorder rewrites unique priorities 1..N” | Pass |
| U5 | `repositories_test.dart`: near-miss `loggedOnly`, countdown/alertTriggered CAS, cancel rules, resolve rules | Pass |
| U6 | `repositories_test.dart`: “countdown and alertTriggered are compare-and-set” (20 concurrent triggers → exactly one `true`) | Pass |
| U7 | `repositories_test.dart`: “cancel works only before the alert is triggered” | Pass |
| U8 | `repositories_test.dart`: “createForAccident is deterministic and idempotent” | Pass |
| U9 | `repositories_test.dart`: “claimForSending has exactly one winner” (20 concurrent claims) | Pass |
| U10 | `phase1_test.dart`: alert backoff bounds/exhaustion; `repositories_test.dart`: retry scheduling and abandonment | Pass |
| U11 | `phase3_test.dart`: cascade cleanup of terminal alerts; `repositories_followup_test.dart`: contact delete keeps alert snapshots | Pass (no public accident delete API) |
| U12 | `repositories_test.dart`: “cooldown merges same-trip and null-trip repeat impacts” | Pass |
| U13 | `phase3_test.dart`: retention cleanup (accidents, trips, debug windows) | Pass |
| U14 | `phase3_test.dart`: “U14: UUIDv7 box keys iterate in chronological order”; `phase1_test.dart`: v7 ordering | Pass |
| U15 | `phase1_test.dart`: “every code matches the documented stable int” | Pass |

## B. Recovery / crash tests

| ID | Covering test | Result |
|---|---|---|
| R1 | `phase3_test.dart`: “R1/R2: a crash between create and markSent resumes without duplicates” (simulated close/reopen, not a real process kill) | Pass (simulated) |
| R2 | `phase3_test.dart`: “R1/R2…”, “resends a sending alert once, then abandons it on a second crash” | Pass |
| R3 | `phase3_test.dart`: “interrupts active trips and fails over countdown accidents” (fresh → triggered, 11 min → expired) | Pass |
| R4 | `phase3_test.dart`: “interrupts active trips…” (`endedAt == lastCheckpointAt`) | Pass |
| R5 | `phase1_test.dart`: corrupt-box quarantine/rebuild; `phase3_test.dart`: snapshot reconcile, tombstone protection, diagnostic log entry | Pass |
| R6 | `phase3_test.dart`: outbox apply/replay/malformed/leftover `.processing` | Pass |
| R7 | `phase3_test.dart`: migration success, failure keeps backup, downgrade refused, fresh baseline | Pass |

### Phase 3 hand-off fixes (extra coverage)

| Fix | Tests | Result |
|---|---|---|
| Recovery hand-off | `phase3_test.dart`: `awaitingInitialAlerts == [fresh.id]`; “does not hand off an accident that already has initial alerts”; “triggeredWithoutInitialAlerts ignores non-initial alerts” | Pass |
| Outbox atomic rename | `phase3_test.dart`: apply/replay/malformed/leftover `.processing` tests | Pass |
| Snapshot writer wiring | `phase3_test.dart`: “rewrites the native snapshot after every contacts/settings write” (add/update/reorder/settings/remove) | Pass |
| Tombstone safety | `phase3_test.dart`: “never restores a contact id that has a local tombstone” | Pass |

## D. Emergency-path non-blocking test

`test/data/phase4_test.dart` (2 tests). The flow reads settings/contacts
synchronously, calls a fake sender immediately, and only then fires the database
write with `unawaited(...)`.

| Scenario | Expected | Result |
|---|---|---|
| Database write never completes (10 s hang) | Sender called immediately; write still pending; trigger < 1 s | Pass |
| Database write throws | Sender called immediately; failure logged as `emergency` / `LogLevel.error` | Pass |

This is a contract test because the real emergency/SMS module is outside this
phase's scope. It proves the documented database contract does not delay the
sender.

## F. Sync & account tests (fake `SyncRemote`)

All rows pass. Files: `test/sync/sync_service_test.dart` (S1–S9, S12–S14) and
`test/auth/offline_owner_gate_test.dart` (S10, S11, plus the offline-owner Home
banner). No real Supabase project or phone is used.

| ID | Covering test | Result |
|---|---|---|
| S1 | `sync_service_test.dart`: “S1: an offline contact change is pushed once and advances watermark” | Pass |
| S2 | `sync_service_test.dart`: “S2: pushing the same batch twice creates no duplicate” | Pass |
| S3 | `sync_service_test.dart`: “S3: a failed batch keeps the watermark at the last success” | Pass |
| S4 | `sync_service_test.dart`: “S4: pull applies a newer remote row and ignores an older one” | Pass |
| S5 | `sync_service_test.dart`: “S5: a remote tombstone hides the row locally” | Pass |
| S6 | `sync_service_test.dart`: “S6: a deleted contact is pushed, then hard-deleted locally” | Pass |
| S7 | `sync_service_test.dart`: “S7: local retention cleanup pushes nothing and leaves no tombstone” | Pass |
| S8 | `sync_service_test.dart`: “S8/S9: restore normalizes history, protects the sender, writes snapshot” (alert `abandoned`/`RESTORED_NOT_SENT`, accident `expired`, trip `interrupted`, sender never called) | Pass |
| S9 | `sync_service_test.dart`: “S8/S9: restore normalizes history, protects the sender, writes snapshot” (snapshot holds restored active contacts) | Pass |
| S10 | `offline_owner_gate_test.dart`: “a different user signing in wipes the previous owner first (S10)” | Pass |
| S11 | `offline_owner_gate_test.dart`: “sign-out final-pushes and stops monitoring before wiping (S11)” | Pass |
| S12 | `sync_service_test.dart`: “S12: syncNow is quiet when offline or there is no session” | Pass |
| S13 | `sync_service_test.dart`: “S13: a hanging/erroring remote never blocks the emergency reads” | Pass |
| S14 | `sync_service_test.dart`: “S14: a request during countdown is deferred until the accident settles” | Pass |

## G. Real-device / manual cloud checks

These require a phone and a Supabase project, so they were **not run** in this
phase. Run them before release and record the device, Android version and date.

- [ ] **Airplane mode:** the app opens with an existing session; detection,
      countdown and local history work; sign-in shows a clear
      “internet required” message.
- [ ] **Expired session offline:** the app still opens and works; it does not
      force a logout; the session refreshes when internet returns.
- [ ] **RLS with two users:** user A creates a contact. User B (signed in) and
      the anon key without login read **0** rows; B cannot update or delete A’s
      rows.
- [ ] **New-phone restore:** log in on phone 2 → contacts, settings and history
      appear from the private cloud account.
- [ ] **Delete account:** server rows are gone, the local data/snapshot is
      wiped, and the app returns to Sign up.

## C. Performance benchmark

Command:

```powershell
<flutter-sdk>\bin\flutter.bat test tool\benchmark.dart
```

The tool prints min/median/p95/max and uses isolated temp directories.

> **WARNING — NOT A PHONE RESULT.** These numbers were measured on a Windows 11
> PC. They are **not representative** of a low-end Android phone and must be
> re-run on a real Android device in profile mode before the docs/05 section C
> targets are accepted.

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

The Windows run is useful only as a smoke check that the operations work and
are not accidentally quadratic. Device model, Android version and profile-mode
numbers must replace this table before release.

## Existing test changes (exact)

Only the following existing tests were modified. Nothing else was changed
without being listed here.

1. **`test/data/repositories_test.dart` — Phase 2 cooldown test (changed in
   Phase 3).**
   - Renamed from “cooldown merges repeat impacts on the same trip only” to
     “cooldown merges same-trip and null-trip repeat impacts”.
   - Null-trip expectation changed from **two separate accidents** to **one
     merged accident with `repeatCount == 1`**.
   - Why: the Phase 3 fix merges two null-trip detections inside the 60 s
     cooldown; a null and a non-null trip still never merge.

2. **`test/data/phase3_test.dart` — “applies accident, countdown, alert sent and
   alert failed events”.**
   - Removed `first.truncated`, `outboxFile().length() == 0` and
     `meta.nativeOutboxCursor == 0`.
   - Added `first.filesProcessed == 1`, `outboxFile()` absent and
     `processingFile()` absent.
   - Why: ingestion is now an atomic rename + delete, not a cursor + truncate.

3. **`test/data/phase3_test.dart` — “skips malformed lines and leaves a partial
   trailing line unread”.**
   - Renamed to “skips malformed lines and consumes the whole renamed batch”.
   - Now expects `malformedLines == 2` (bad JSON line + truncated trailing
     line), `filesProcessed == 1`, both files absent, and no accident created
     for the partial line. The second-pass partial-line assertions were removed.
   - Why: the renamed file is one batch and the native contract requires one
     complete line per event.

4. **`test/data/phase3_test.dart` — “resets a cursor that is beyond the file
   length”.**
   - Replaced with “processes a leftover .processing batch before the live
     file”.
   - Why: the cursor no longer exists; a leftover `.processing` file is the
     real crash-recovery case.

5. **`test/data/phase3_test.dart` — “interrupts active trips and fails over
   countdown accidents”.**
   - Added one assertion: `expect(report.awaitingInitialAlerts, [fresh.id])`.
   - Why: asserts the new recovery hand-off list. No expectation was removed.

6. **`test/data/phase3_test.dart` — “Snapshot writer wiring” group
   (Phase 8 determinism fix).**
   - Removed the `_waitForSnapshot` polling helper (3-second loop, 10 ms
     sleeps) and replaced it with `_readSnapshot`, which only reads/decodes the
     file and fails if it is missing.
   - `setUp` now awaits `local.flush()` instead of polling for the initial
     snapshot.
   - After every add/update/reorder/settings-update/remove the test now awaits
     `local.flush()` and then reads the file directly. `flush()` awaits the last
     scheduled snapshot write, and `NativeSnapshotWriter` serializes writes
     internally, so all earlier writes are drained too.
   - Why: the old test raced the fire-and-forget snapshot writer and could fail
     on a slow machine even though the writer was correct. No assertion was
     weakened: the same payloads, contact order and countdown value are checked.

No other existing test was modified. The `LocalData` test in
`repositories_test.dart` was **not** edited; `LocalData.close()` now drains the
last fire-and-forget snapshot write so the existing temp-directory cleanup no
longer races with the writer.

## Not run in this phase

Sections **E** (real device), **G** (manual cloud/RLS and account flows) and the
real-device part of **C** were not run. They require a phone and a Supabase
project. Section **F** is covered by automated tests with a fake `SyncRemote`.
The Phase 9 sign-up consent/UI wiring/manifest/repository-interface changes did
not add or change tests; `flutter analyze` and the full `flutter test` suite
were re-run after them.
