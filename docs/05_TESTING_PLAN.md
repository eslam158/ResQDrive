# 05 — Testing Plan (Database module)
العربي: خطة اختبار الـ database: وحدات، أداء، تزامن، انهيار، وجهاز حقيقي.

## A. Unit tests (`flutter test`, Hive in a temp directory)
| ID | Test | Expected |
|---|---|---|
| U1 | CRUD for each repository | create/read/update/delete correct |
| U2 | Contact phone normalization (`01200000000`, `+20 120 000 0000`, `0020…`, invalid) | E.164 or validation error |
| U3 | Duplicate contact phone | rejected |
| U4 | Contact priority reorder | priorities unique 1..N |
| U5 | Accident state machine | illegal transitions rejected |
| U6 | `markAlertTriggered` called twice / concurrently | exactly one `true` |
| U7 | `cancel` after `alertTriggered` | returns false |
| U8 | Alert key determinism: create same alert twice | 1 record |
| U9 | `claimForSending` called 20× in parallel | exactly 1 winner |
| U10 | Retry: failed → nextRetryAt follows backoff + jitter bounds; stops at max/60 min → abandoned | |
| U11 | Cascade delete accident → alerts removed; delete contact → old alerts keep snapshot | |
| U12 | Cooldown: second detection within 60 s increments `repeatCount` | |
| U13 | Retention cleanup: removes only eligible data; never pending alerts / active accident | |
| U14 | Keys of UUIDv7 box iterate in chronological order | |
| U15 | Enum code stability (golden test of int codes) | |

## B. Recovery / crash tests
| ID | Test |
|---|---|
| R1 | Kill process (integration test) between `createForAccident` and `markSent` → restart → alert resumes, no duplicate |
| R2 | Alert left in `sending` → recovery resends once with `RESENT_AFTER_CRASH` |
| R3 | Accident in `countdown` older than countdown+grace → alert (age<10 min) or `expired` |
| R4 | Active trip + no service → `interrupted` with last checkpoint |
| R5 | Corrupt box file (truncate bytes) → app starts, box recreated, contacts rebuilt from snapshot, log entry written |
| R6 | Native outbox ingestion twice → no duplicates (idempotent) |
| R7 | Migration v1→v2 on a seeded database; failed migration keeps backup |

## C. Performance benchmark (run in profile mode on a **real low-end Android phone**)
| Operation | Target (p95) |
|---|---|
| Open critical boxes (cold start) | < 150 ms |
| `recordDetected` write | < 100 ms |
| `createForAccident` for 5 contacts (`putAll`) | < 100 ms |
| `activeOrdered()` read | < 1 ms |
| History query (50 trips) | < 20 ms |
| 10 000 trips seeded: open + summary | measure & report |
Report min/median/p95/max, device model, Android version. Measure each independently (as the project requires).

## D. Emergency-path non-blocking test
Inject a database that hangs for 10 s (and one that throws). The simulated alert must still call the sender within the target (< 1 s processing). Expected: DB failure is logged; SMS path not delayed.

## E. Real-device checklist
Airplane mode (no signal) → alert becomes `failed` → restore signal → retried once, delivered. Force-stop the app mid-countdown. Reboot the phone with pending alerts. Battery check over a 1-hour monitored trip (DB writes per hour counted).

## F. Sync & account tests (use a fake `SyncRemote`)
| ID | Test | Expected |
|---|---|---|
| S1 | Change a contact offline, then `syncNow` | 1 upsert; watermark advanced |
| S2 | Push same batch twice | no duplicates (idempotent) |
| S3 | Push fails midway (fake throws on batch 2) | watermark only for batch 1; retry completes |
| S4 | Pull newer remote row | local updated; older remote row ignored (LWW) |
| S5 | Tombstone from remote | row hidden locally |
| S6 | User deletes a contact | `deletedAt` set, pushed, then hard-deleted locally |
| S7 | Retention cleanup | nothing pushed, no tombstones |
| S8 | **Restore on empty DB** whose remote has a pending alert + countdown accident + active trip | alert `abandoned` (`RESTORED_NOT_SENT`), accident `expired`, trip `interrupted`; **sender never called** |
| S9 | After restore | snapshot file holds the restored active contacts |
| S10 | Different user logs in on a phone with another owner | local data wiped first |
| S11 | Sign out | final push attempted, Hive user data + snapshot cleared, monitoring stop requested |
| S12 | `syncNow` offline / no session | returns quietly, status = offline |
| S13 | Emergency flow with a `SyncRemote` that hangs/throws | alert path unaffected |
| S14 | Sync requested during active countdown | deferred until accident settled |

## G. Real-device / manual cloud checks
- Airplane mode: app opens with an existing session, detection and countdown work; sign-in shows a clear "internet required".
- Expired session offline: app still works, no forced logout; refreshes when internet returns.
- **RLS:** user A creates a contact; user B and the anon key without login read 0 rows; B cannot update/delete A's rows.
- New-phone scenario: log in on phone 2 → contacts, settings, history appear.
- Delete account: server rows gone, app returns to Sign up.

## H. Deliverable
`docs/TEST_REPORT.md` with a table of IDs above, result, date, device.
