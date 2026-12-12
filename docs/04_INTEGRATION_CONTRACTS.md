# 04 — Integration Contracts (what each teammate gets from / gives to the database)
العربي: ده الاتفاق بين الـ DB وكل عضو في الفريق. أي تغيير هنا لازم الكل يوافق عليه.

## 1. Public API (Dart) — only repositories are public
```dart
abstract class SettingsRepository {
  AppSettings get current;                    // sync
  Stream<AppSettings> watch();
  Future<void> update(AppSettings Function(AppSettings) change);
}
abstract class ContactsRepository {
  List<EmergencyContact> activeOrdered();     // sync, in-memory, for the emergency path
  Stream<List<EmergencyContact>> watchAll();
  Future<Result<EmergencyContact>> add(String name, String rawPhone, {String? relationship});
  Future<Result<void>> update(EmergencyContact c);
  Future<void> remove(String id);
  Future<void> reorder(List<String> idsInPriorityOrder);
}
abstract class TripRepository {
  Future<Trip> start({double? lat, double? lng});
  Future<void> checkpoint(String id, {double? lat, double? lng, double? distanceM, double? maxSpeedMps});
  Future<void> end(String id, {double? lat, double? lng});
  Stream<List<Trip>> watchRecent({int limit = 50});
  HistorySummary summary();                   // tripCount, accidentCount, lastTrip
}
abstract class AccidentRepository {
  Future<Accident> recordDetected(DetectionResult r, {String? tripId, GpsFix? fix});   // returns fast
  Future<bool> markCountdownStarted(String id, int countdownSec);                       // CAS
  Future<bool> cancel(String id);                                                       // CAS; false if already triggered
  Future<bool> markAlertTriggered(String id, TriggerReason reason);                     // CAS: only once
  Future<void> updateLocation(String id, GpsFix fix);
  Future<void> markResolved(String id);
  Stream<List<Accident>> watchAll({bool crashOnly = true});
}
abstract class AlertRepository {
  Future<List<EmergencyAlert>> createForAccident(Accident a, List<EmergencyContact> to, String message);
  Future<bool> claimForSending(String alertId);        // exactly one winner
  Future<void> markSent(String id);
  Future<void> markDelivered(String id);
  Future<void> markFailed(String id, {required String code, String? message});
  Future<void> cancelPendingFor(String accidentId);
  List<EmergencyAlert> due(int nowMs);                  // PendingAlertsQueue
  Stream<List<EmergencyAlert>> watchForAccident(String accidentId);
}
```
Every write method returns a `Future`, but the **emergency code must call them with `unawaited(...)`** and must not depend on the result to send the SMS.

## 2. Member 2 — UI
- Gets `Stream`s / `ValueListenable`s; no Hive types leak into widgets (map to plain view models).
- Replace hard-coded `0` in History with `TripRepository.summary()`.
- Settings screen must add: countdown, sound, vibration, alert policy, contacts list.
- Countdown screen reads `countdownSec` from settings (not `20`).
- Writes only through repositories.

## 3. Member 1 — AI (Islam)
Gives the DB layer one object per detection:
```
DetectionResult { eventClass(normal|nearMiss|crash), confidence(0..1), probabilities{normal,nearMiss,crash},
                  modelName, modelVersion, windowStartMs, windowEndMs, peakAccelG? }
```
Only `nearMiss`/`crash` are stored. Please confirm: units of acceleration, input window length, sample rate.

## 4. Member 4 — Native/Sensors (Shaimaa)
- Calls (via channel) `tripStarted`, `tripEnded`, `serviceStarted`, `serviceStopped`, `serviceDied` → DB writes Trip/Log entries. Heartbeats are **not** sent to the DB.
- Reads `emergency_snapshot.json` and writes `native_outbox.jsonl` (formats below).
- `BOOT_COMPLETED` → restart service → Dart recovery runs when engine starts.

## 5. Member 5 — GPS/Emergency (Karim)
- Gives `GpsFix {lat, lng, accuracyM, timestampMs, speedMps?, source(fresh|lastKnown)}`.
- Builds the message text; the DB stores it as-is. Message must include time, Google Maps link, accuracy and `referenceCode`.
- Sender flow: `claimForSending` → send → `markSent/markFailed`. Retry scheduling uses `AlertRepository.due()` + backoff from the architecture doc.
- Countdown runs in the emergency layer; DB only records transitions.

## 6. Native snapshot — `emergency_snapshot.json` (written by Dart, read by Kotlin)
Location: app private `filesDir`. Written to `.tmp` then atomically renamed. Dart rewrites it immediately after every contacts/settings write (add/update/remove/reorder and settings update). The rewrite is fire-and-forget: the write path never waits for the file, and failures are logged.
```json
{ "version": 1, "writtenAt": 1767000000000,
  "settings": { "countdownSec": 10, "alertPolicy": 1, "immediateAlertThreshold": 0.9,
                "maxRetries": 8, "sendCancellationUpdate": true, "userDisplayName": "Beshoy", "languageCode": "ar" },
  "contacts": [ { "id": "…", "name": "…", "phoneE164": "+20…", "priority": 1 } ] }
```
(Only active contacts, sorted by priority.)

## 7. Native outbox — `native_outbox.jsonl` (written by Kotlin, ingested by Dart)
One JSON object per line, append-only, each with a unique `eventId` so ingestion is idempotent:
```json
{"eventId":"…","type":"accident_detected","at":1767000000000,"accidentId":"…","eventClass":"crash","confidence":0.93,"lat":30.0,"lng":31.2,"accuracyM":12.0,"speedMps":22.0}
{"eventId":"…","type":"countdown_started","at":…,"accidentId":"…","sec":10}
{"eventId":"…","type":"countdown_cancelled","at":…,"accidentId":"…"}
{"eventId":"…","type":"alert_sent","at":…,"accidentId":"…","contactId":"…","kind":"initial","body":"ResQDrive: …"}
{"eventId":"…","type":"alert_failed","at":…,"accidentId":"…","contactId":"…","kind":"initial","body":"ResQDrive: …","code":"NO_SERVICE"}
```
`body` is the exact text the phone sent (or tried to send). It is optional for old writers, but without it the alert row Dart records for a native send has no message text.
**Write contract (Kotlin):** for every event, open the file in **append mode**, write exactly one complete line ending in `\n`, and **close the file**. Never keep it open across events and never write a partial line; the rename hand-off below treats the file as one consistent batch.

**Consume contract (Dart):**
1. If `native_outbox.processing` exists from a previous crash, apply and delete it first.
2. Atomically rename `native_outbox.jsonl` → `native_outbox.processing`.
3. Read the renamed batch, apply every line through the repositories, then delete it.
4. Repeat on the next pass.

There is no byte cursor and no truncation. Replays are harmless because accident ids and alert keys are deterministic and every repository transition is a compare-and-set.

A native send happens without Hive, so when an `alert_sent`/`alert_failed` line arrives for an alert Dart does not have yet, ingestion creates that one row (same deterministic key, the contact named in the line, the `body` text) and moves the accident out of `countdown`. Otherwise the app would show an accident that was never alerted and recovery would later queue the same alert again, offering a second send for a message that is already on its way.

## 8. Cloud: Auth + Sync interfaces (Supabase)
```dart
abstract class AuthRepository {
  AppUser? get currentUser;                       // from locally stored session, works offline
  Stream<AppUser?> authChanges();
  Future<Result<AppUser>> signUp(String email, String password, {String? displayName}); // online only
  Future<Result<AppUser>> signIn(String email, String password);                        // online only
  Future<Result<void>> sendPasswordReset(String email);                                 // online only
  Future<Result<void>> signOut({bool wipeLocalData = true});  // final push attempt, stop monitoring, wipe
  Future<Result<void>> deleteAccount();                       // Edge Function, then wipe
}
abstract class SyncService {
  Stream<SyncStatus> watchStatus();   // idle | syncing | offline | error ; lastSyncedAt ; pendingCount
  Future<void> syncNow();             // push then pull; safe anytime; no-op if offline / no session
  Future<RestoreResult> restoreFromCloud();   // full pull for a new phone, with progress
  void requestSync({bool debounce = true});   // called by repositories after writes
}
abstract class SyncRemote {           // the only place that knows Supabase
  Future<void> upsert(String table, List<Map<String, dynamic>> rows);
  Future<List<Map<String, dynamic>>> pullSince(String table, String? cursor, {int limit = 500});
  Future<void> deleteAccount();
}
```
- **UI (Member 2)** needs: Sign up, Log in (+ forgot password), Account screen (email, last synced, "Sync now", Log out, Delete account) and a small sync-status indicator. OpenCode adds minimal working versions in `lib/features/auth/`; the UI member restyles them.
- **App start gate:** session exists → Home (even offline); no session → Login/Sign up (internet needed once).
- **Emergency (Karim) / Native (Shaimaa):** must not call `AuthRepository`/`SyncService`. After restore or any contacts/settings change, Dart rewrites `emergency_snapshot.json`.
- **Logout warning:** monitoring and alerts stop on this phone.

## 9. Questions I must ask the team
1. Shaimaa: will the detection run in Kotlin or in Dart? (decides Option A/B)
2. Islam: window length, sample rate, units, does a model give severity?
3. Karim: SMS via `SmsManager` directly? Google Play policy plan? Delivery reports supported?
4. UI member: which state management will be used (setState / Provider / Riverpod / Bloc)?
5. Team: is an account required before first use? Email confirmation on or off for the demo?
