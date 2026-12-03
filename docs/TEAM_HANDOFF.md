# Team Handoff

Per-teammate checklist derived from `docs/04_INTEGRATION_CONTRACTS.md` and the
implemented data layer. Read `docs/DATA_LAYER_USAGE.md` first for code examples.
Nothing here changes the architecture contract; it lists what each member must
call or provide.

## Everyone

- [ ] Import only `package:risk_drive/data/data.dart` for local data. Never
      import `data/db/...`, Hive, Auth, Sync or Supabase from the emergency
      path.
- [ ] Treat every repository write as a `Future`, but do not make the emergency
      sender depend on it. Use `unawaited(...)` on the emergency path.
- [ ] Read contacts/settings through the synchronous getters:
      `contacts.activeOrdered()` and `settings.current`.
- [ ] Do not change field indices in `lib/data/models/`; they are fixed by
      `docs/03_DATA_MODELS.md`.
- [ ] Add new behaviour in the owning layer. The data layer does not send SMS,
      run the AI model, read sensors or call Supabase.

## Member 2 — UI

- [ ] Build Sign up, Log in (+ forgot password), Account (email, last synced,
      “Sync now”, Log out, Delete account) and a small sync-status indicator.
- [ ] Use `AuthRepository` for `signUp` / `signIn` / `sendPasswordReset` /
      `signOut` / `deleteAccount`; use `SyncService.watchStatus()` and
      `syncNow()`.
- [ ] Map streams to plain view models. No Hive types in widgets.
- [ ] History must call `TripRepository.summary()` and show
      `tripCount` / `accidentCount` / `lastTrip`; never hard-code `0`.
- [ ] The countdown screen must read `AppSettings.safeCountdownSec`, not `20`.
- [ ] Persist theme/language through `SettingsRepository.update(...)`
      (`isDarkMode`, `languageCode`); `lib/main.dart` already restores them at
      startup.
- [ ] Settings screen must expose countdown, sound, vibration, alert policy and
      the contacts list. Write only through repositories.
- [ ] Sign-up must keep the privacy/consent text and the required checkbox.
- [ ] Restyle the existing auth/screens if needed, but keep the data calls and
      the consent requirement.

## Member 1 — AI (Islam)

- [ ] Provide one `DetectionResult` per detection:
      `eventClass` (`normal` / `nearMiss` / `crash`), `confidence` (0–1),
      `probabilities`, `modelName`, `modelVersion`, `windowStartMs`,
      `windowEndMs`, optional `peakAccelG`.
- [ ] Only `nearMiss`, `crash` and `manualSos` are storable; `normal` must not be
      sent to the repository.
- [ ] Call `accidents.recordDetected(result, tripId: ..., fix: ...)` with
      `unawaited(...)` on the live path; it returns quickly and merges repeat
      impacts inside the 60 s cooldown.
- [ ] Confirm with the team: acceleration units, input window length, sample
      rate, and whether the model produces `Severity`.
- [ ] Do not call alert or SMS code. The emergency layer decides to trigger.

## Member 4 — Native/Sensors (Shaimaa)

- [ ] Send lifecycle events (`tripStarted`, `tripEnded`, `serviceStarted`,
      `serviceStopped`, `serviceDied`) through the channel so the DB writes the
      Trip/Log entry. Heartbeats are not persisted.
- [ ] Read `emergency_snapshot.json` from the app private `filesDir` for the
      countdown, message settings and active contacts. It is written atomically
      by Dart after every settings/contacts write.
- [ ] Write `native_outbox.jsonl` for every event: open in **append mode**,
      write **one complete JSON line** ending in `\n`, then **close**. Never
      keep it open across events and never write a partial line.
- [ ] Emit the documented event types: `accident_detected`,
      `countdown_started`, `countdown_cancelled`, `alert_sent`,
      `alert_failed` (with `eventId`, `at`, `accidentId`, `contactId`, `kind`
      where applicable).
- [ ] Let Dart ingest the outbox. Do not edit the snapshot and do not call
      repositories from Kotlin.
- [ ] `BOOT_COMPLETED` → restart the service → Dart recovery runs when the
      engine starts. Make sure the outbox survives process death.

## Member 5 — GPS/Emergency (Karim)

- [ ] Provide `GpsFix {lat, lng, accuracyM, timestampMs, speedMps?, source}`
      with `source` = `fresh` or `lastKnown`. Use the synchronous settings
      timeout for freshness.
- [ ] Build the message text (time, Google Maps link, accuracy, `referenceCode`)
      and pass it to `alerts.createForAccident(...)` as-is.
- [ ] Sender flow: `claimForSending(id)` → send → `markSent(id)` or
      `markFailed(id, code: ...)`; `due(nowMs)` is the pending queue.
      `claimForSending` has exactly one winner.
- [ ] Read contacts with `contacts.activeOrdered()` and settings with
      `settings.current`; both are synchronous and in-memory.
- [ ] Use `unawaited(...)` for DB writes on the emergency path. Never import
      Auth/Sync/Supabase.
- [ ] Run the countdown in the emergency layer; the DB only records
      `markCountdownStarted`, `markAlertTriggered`, `cancel`, `markResolved`.
- [ ] After recovery, send first alerts for
      `RecoveryReport.awaitingInitialAlerts` and
      `accidents.triggeredWithoutInitialAlerts()`. Do not resend for accidents
      that already have initial alerts.
- [ ] Confirm SMS transport (`SmsManager`), Google Play policy plan and whether
      delivery reports are available.

## Release checklist (owner TBD)

- [ ] Change `applicationId` from the template value before a store release
      (not done in Phase 9).
- [ ] Keep `android:allowBackup="false"` and the `INTERNET` permission.
- [ ] Run the manual section-G checks in `docs/TEST_REPORT.md` on a real phone
      and a real Supabase project.
