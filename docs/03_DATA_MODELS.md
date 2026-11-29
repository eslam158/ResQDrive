# 03 — Data Models (field-level spec)
Rule: append-only. New fields get a **new** index. Never reorder/reuse. Times = epoch ms UTC `int`. Units = SI.
العربي: القاعدة: إضافة فقط. أي حقل جديد ياخد رقم جديد. ماتغيّرش ترتيب ولا تعيد استخدام رقم.

## typeIds
| typeId | Type |
|---|---|
| 1 | AppSettings |
| 2 | EmergencyContact |
| 3 | Trip |
| 4 | Accident |
| 5 | EmergencyAlert |
| 6 | LogEntry |
| 7 | DebugWindow (optional) |
| 20+ | enums |

## Enums (stored by explicit int code; 0 = unknown/safe fallback)
- TripStatus: unknown0, active1, completed2, interrupted3
- EventClass: unknown0, nearMiss1, crash2, manualSos3
- Severity: unknown0, minor1, moderate2, severe3
- DetectionSource: unknown0, aiCnn1, aiRf2, manualSos3, testButton4
- LocationSource: none0, fresh1, lastKnown2
- AccidentStatus: unknown0, loggedOnly1, detected2, countdown3, cancelled4, alertTriggered5, resolved6, expired7
- TriggerReason: none0, countdownExpired1, immediatePolicy2, manualSos3, recoveryAfterRestart4
- AlertSummary: none0, pending1, partial2, sent3, failed4
- AlertChannel: unknown0, sms1, call2, internet3
- AlertKind: initial1, cancellation2, update3
- AlertStatus: unknown0, queued1, sending2, sentToCarrier3, delivered4, failed5, cancelled6, abandoned7
- AlertPolicy: countdownAlways1, immediateOnHighConfidence2
- LogLevel: info1, warning2, error3

## AppSettings (typeId 1, key `app_settings`)
| # | Field | Type | Default | Notes |
|---|---|---|---|---|
| 0 | countdownSec | int | 10 | clamp 5–30 |
| 1 | soundEnabled | bool | true | |
| 2 | vibrationEnabled | bool | true | |
| 3 | automaticMonitoring | bool | false | auto-start on boot/when driving |
| 4 | alertPolicy | AlertPolicy | countdownAlways | |
| 5 | detectionThreshold | double | 0.70 | min crash confidence to start countdown |
| 6 | immediateAlertThreshold | double | 0.90 | used only with immediateOnHighConfidence |
| 7 | gpsFreshFixTimeoutSec | int | 5 | never wait longer |
| 8 | maxRetries | int | 8 | |
| 9 | sendCancellationUpdate | bool | true | |
| 10 | userDisplayName | String? | null | used in SMS text |
| 11 | isDarkMode | bool | true | matches current UI default |
| 12 | languageCode | String | 'ar' | matches current UI default |
| 13 | debugLogging | bool | false | |
| 14 | onboardingCompleted | bool | false | |
| 15 | updatedAt | int | now | sync |
(Removed: `emergencyContacts`.)

## EmergencyContact (typeId 2, key = id)
| # | Field | Type | Notes |
|---|---|---|---|
| 0 | id | String | UUIDv4 |
| 1 | name | String | 1–60 chars |
| 2 | phoneE164 | String | unique, validated |
| 3 | phoneDisplay | String | what the user typed |
| 4 | priority | int | 1 = first, unique, re-numbered on reorder |
| 5 | isActive | bool | |
| 6 | relationship | String? | optional |
| 7 | createdAt | int | |
| 8 | updatedAt | int | sync (set on every change) |
| 9 | deletedAt | int? | tombstone (sync) |

## Trip (typeId 3, key = id UUIDv7)
| # | Field | Type | Notes |
|---|---|---|---|
| 0 | id | String | |
| 1 | startedAt | int | |
| 2 | endedAt | int? | |
| 3 | startLat | double? | |
| 4 | startLng | double? | |
| 5 | endLat | double? | |
| 6 | endLng | double? | |
| 7 | lastLat | double? | checkpoint |
| 8 | lastLng | double? | checkpoint |
| 9 | lastCheckpointAt | int? | |
| 10 | distanceM | double | default 0 |
| 11 | maxSpeedMps | double | default 0 |
| 12 | accidentCount | int | denormalized (crash/SOS only) |
| 13 | status | TripStatus | |
| 14 | updatedAt | int | sync |
| 15 | deletedAt | int? | tombstone |

## Accident (typeId 4, key = id UUIDv7)
| # | Field | Type | Notes |
|---|---|---|---|
| 0 | id | String | |
| 1 | tripId | String? | |
| 2 | detectedAt | int | |
| 3 | eventClass | EventClass | |
| 4 | confidence | double | 0–1 |
| 5 | severity | Severity | default unknown |
| 6 | modelName | String? | e.g. `cnn_v6_10` |
| 7 | modelVersion | String? | |
| 8 | detectionSource | DetectionSource | |
| 9 | peakAccelG | double? | |
| 10 | lat | double? | |
| 11 | lng | double? | |
| 12 | locationAccuracyM | double? | |
| 13 | locationTimestamp | int? | |
| 14 | locationSource | LocationSource | |
| 15 | speedMps | double? | |
| 16 | status | AccidentStatus | |
| 17 | triggerReason | TriggerReason | |
| 18 | countdownSec | int? | copy of setting at that time |
| 19 | countdownStartedAt | int? | |
| 20 | cancelledAt | int? | |
| 21 | alertTriggeredAt | int? | |
| 22 | resolvedAt | int? | |
| 23 | alertSummary | AlertSummary | |
| 24 | repeatCount | int | default 0 |
| 25 | referenceCode | String | 4–6 chars from id, shown in SMS |
| 26 | updatedAt | int | sync |
| 27 | deletedAt | int? | tombstone |
Location can be filled later (`updateLocation`) when a fresh fix arrives; the first record may have `lastKnown` or `none`.

## EmergencyAlert (typeId 5, key = deterministic)
Key = `{accidentId}:{contactId}:{channel}:{kind}`
| # | Field | Type | Notes |
|---|---|---|---|
| 0 | id | String | = key |
| 1 | accidentId | String | |
| 2 | contactId | String | may no longer exist |
| 3 | contactNameSnapshot | String | |
| 4 | phoneSnapshot | String | E.164 |
| 5 | channel | AlertChannel | |
| 6 | kind | AlertKind | |
| 7 | message | String | exact text sent |
| 8 | status | AlertStatus | |
| 9 | retryCount | int | |
| 10 | nextRetryAt | int? | |
| 11 | createdAt | int | |
| 12 | lastAttemptAt | int? | |
| 13 | sentAt | int? | |
| 14 | deliveredAt | int? | |
| 15 | errorCode | String? | e.g. `NO_SERVICE`, `RESENT_AFTER_CRASH` |
| 16 | errorMessage | String? | |
| 17 | updatedAt | int | sync |
| 18 | deletedAt | int? | tombstone |

## LogEntry (typeId 6, LazyBox) — id, at(int), level, tag, message, accidentId?
## DebugWindow (typeId 7, optional LazyBox) — accidentId, capturedAt, sampleRateHz, channels, Uint8List data
## Meta (plain keys) — `schemaVersion`(int), `installId`(String), `activeTripId`(String?), `lastCleanupAt`(int), `cleanShutdown`(bool), `nativeOutboxCursor`(int)
Sync keys: `ownerUserId`(String?), `lastPushAtMs`(Map table→int), `lastPullCursor`(Map table→String ISO timestamp), `lastFullRestoreAt`(int?), `lastSyncOkAt`(int?)

## Sync rules for models
- Every repository write sets `updatedAt = nowMs`. Reads hide `deletedAt != null`.
- User delete = set `deletedAt` (tombstone, synced); hard-delete the tombstone locally after it was pushed.
- Retention cleanup = hard delete, **no** tombstone, never synced.
- Cloud columns are snake_case with `_ms` suffix for times (see `supabase/migrations/0001_init.sql`); enums use the same int codes.
- Not synced: `debugLogging`, Meta, LogEntry, DebugWindow.
