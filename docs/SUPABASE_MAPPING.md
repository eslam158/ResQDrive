# Supabase Mapping — Dart models → Postgres

This is the field-level contract Phase 7 will implement in the remote mapper.
It maps every **synced** Dart field to its column in
`supabase/migrations/0001_init.sql`.

- Hive stays the source of truth on the phone; these tables are a per-user backup.
- Cloud columns are `snake_case`; every epoch-ms time gets a `_ms` suffix.
- Enum values are stored as their stable `code` int (see `lib/data/enums/enums.dart`).
- `user_id` is added by the cloud row (from `auth.uid()` / the caller's JWT), not by Dart.
- `server_updated_at` is owned by the server trigger, not by Dart.

## Type mapping rules

| Dart type | Postgres type | Notes |
|---|---|---|
| `int` (time, epoch ms) | `bigint` + `_ms` | same value as Hive, UTC ms |
| `int` (counter / seconds / priority) | `int` | no `_ms` suffix |
| `double` | `double precision` | SI units as in `docs/03` |
| `bool` | `boolean` | |
| `String` | `text` | |
| `String?` | `text` / `bigint` / `int` / `double precision` (nullable) | |
| `String` holding a UUID (`id`, `tripId`, `accidentId`, `contactId`) | `uuid` | exception: `emergency_alerts.id` is `text` |
| enum | `smallint` | stores `enum.code`, never the enum name |

## `AppSettings` → `public.app_settings` (one row per user)

Cloud row key: `user_id` (there is no Dart `id`).

| Dart field | SQL column | SQL type | Notes |
|---|---|---|---|
| `countdownSec` | `countdown_sec` | `int` | check 5–30, matching `safeCountdownSec` |
| `soundEnabled` | `sound_enabled` | `boolean` | |
| `vibrationEnabled` | `vibration_enabled` | `boolean` | |
| `automaticMonitoring` | `automatic_monitoring` | `boolean` | |
| `alertPolicy` | `alert_policy` | `smallint` | `AlertPolicy.code` (1/2) |
| `detectionThreshold` | `detection_threshold` | `double precision` | |
| `immediateAlertThreshold` | `immediate_alert_threshold` | `double precision` | |
| `gpsFreshFixTimeoutSec` | `gps_fresh_fix_timeout_sec` | `int` | |
| `maxRetries` | `max_retries` | `int` | |
| `sendCancellationUpdate` | `send_cancellation_update` | `boolean` | |
| `userDisplayName` | `user_display_name` | `text` nullable | |
| `isDarkMode` | `is_dark_mode` | `boolean` | |
| `languageCode` | `language_code` | `text` | |
| `onboardingCompleted` | `onboarding_completed` | `boolean` | |
| `updatedAt` | `updated_at_ms` | `bigint` | LWW value written by the repository |
| — | `user_id` | `uuid` PK | cloud-only, `auth.uid()` |
| — | `server_updated_at` | `timestamptz` | cloud-only, server trigger / pull cursor |

**Not synced:** `debugLogging` has no column. It is device-local by design.

## `EmergencyContact` → `public.emergency_contacts`

Primary key: `(user_id, id)`.

| Dart field | SQL column | SQL type | Notes |
|---|---|---|---|
| `id` | `id` | `uuid` | `String` UUIDv4 in Dart |
| `name` | `name` | `text` | |
| `phoneE164` | `phone_e164` | `text` | |
| `phoneDisplay` | `phone_display` | `text` | |
| `priority` | `priority` | `int` | |
| `isActive` | `is_active` | `boolean` | |
| `relationship` | `relationship` | `text` nullable | |
| `createdAt` | `created_at_ms` | `bigint` | |
| `updatedAt` | `updated_at_ms` | `bigint` | LWW |
| `deletedAt` | `deleted_at_ms` | `bigint` nullable | tombstone, synced |
| — | `user_id` | `uuid` | cloud-only |
| — | `server_updated_at` | `timestamptz` | cloud-only |

## `Trip` → `public.trips`

Primary key: `(user_id, id)`.

| Dart field | SQL column | SQL type | Notes |
|---|---|---|---|
| `id` | `id` | `uuid` | `String` UUIDv7 in Dart |
| `startedAt` | `started_at_ms` | `bigint` | |
| `endedAt` | `ended_at_ms` | `bigint` nullable | |
| `startLat` | `start_lat` | `double precision` nullable | |
| `startLng` | `start_lng` | `double precision` nullable | |
| `endLat` | `end_lat` | `double precision` nullable | |
| `endLng` | `end_lng` | `double precision` nullable | |
| `lastLat` | `last_lat` | `double precision` nullable | |
| `lastLng` | `last_lng` | `double precision` nullable | |
| `lastCheckpointAt` | `last_checkpoint_at_ms` | `bigint` nullable | |
| `distanceM` | `distance_m` | `double precision` | meters |
| `maxSpeedMps` | `max_speed_mps` | `double precision` | m/s |
| `accidentCount` | `accident_count` | `int` | |
| `status` | `status` | `smallint` | `TripStatus.code` |
| `updatedAt` | `updated_at_ms` | `bigint` | LWW |
| `deletedAt` | `deleted_at_ms` | `bigint` nullable | tombstone |
| — | `user_id` | `uuid` | cloud-only |
| — | `server_updated_at` | `timestamptz` | cloud-only |

Note: the SQL fallback default for `status` is `0` (`unknown`), while the Dart
constructor default is `active` (1). The mapper always writes the real code, so
the fallback only matters for a hand-written insert that omits the column.

## `Accident` → `public.accidents`

Primary key: `(user_id, id)`.

| Dart field | SQL column | SQL type | Notes |
|---|---|---|---|
| `id` | `id` | `uuid` | `String` UUIDv7 in Dart |
| `tripId` | `trip_id` | `uuid` nullable | no FK on purpose (out-of-order push) |
| `detectedAt` | `detected_at_ms` | `bigint` | |
| `eventClass` | `event_class` | `smallint` | `EventClass.code` |
| `confidence` | `confidence` | `double precision` | 0–1 |
| `severity` | `severity` | `smallint` | `Severity.code` |
| `modelName` | `model_name` | `text` nullable | |
| `modelVersion` | `model_version` | `text` nullable | |
| `detectionSource` | `detection_source` | `smallint` | `DetectionSource.code` |
| `peakAccelG` | `peak_accel_g` | `double precision` nullable | g |
| `lat` | `lat` | `double precision` nullable | |
| `lng` | `lng` | `double precision` nullable | |
| `locationAccuracyM` | `location_accuracy_m` | `double precision` nullable | meters |
| `locationTimestamp` | `location_timestamp_ms` | `bigint` nullable | |
| `locationSource` | `location_source` | `smallint` | `LocationSource.code` |
| `speedMps` | `speed_mps` | `double precision` nullable | m/s |
| `status` | `status` | `smallint` | `AccidentStatus.code` |
| `triggerReason` | `trigger_reason` | `smallint` | `TriggerReason.code` |
| `countdownSec` | `countdown_sec` | `int` nullable | snapshot at detection time |
| `countdownStartedAt` | `countdown_started_at_ms` | `bigint` nullable | |
| `cancelledAt` | `cancelled_at_ms` | `bigint` nullable | |
| `alertTriggeredAt` | `alert_triggered_at_ms` | `bigint` nullable | |
| `resolvedAt` | `resolved_at_ms` | `bigint` nullable | |
| `alertSummary` | `alert_summary` | `smallint` | `AlertSummary.code` |
| `repeatCount` | `repeat_count` | `int` | |
| `referenceCode` | `reference_code` | `text` **not null** | always set from `referenceCodeFor(id)` |
| `updatedAt` | `updated_at_ms` | `bigint` | LWW |
| `deletedAt` | `deleted_at_ms` | `bigint` nullable | tombstone |
| — | `user_id` | `uuid` | cloud-only |
| — | `server_updated_at` | `timestamptz` | cloud-only |

## `EmergencyAlert` → `public.emergency_alerts`

Primary key: `(user_id, id)`. `id` is the deterministic text key
`{accidentId}:{contactId}:{channel}:{kind}`.

| Dart field | SQL column | SQL type | Notes |
|---|---|---|---|
| `id` | `id` | `text` | not a UUID, so `text` on purpose |
| `accidentId` | `accident_id` | `uuid` | `String` UUID in Dart |
| `contactId` | `contact_id` | `uuid` | may reference a deleted contact |
| `contactNameSnapshot` | `contact_name_snapshot` | `text` | keeps history readable |
| `phoneSnapshot` | `phone_snapshot` | `text` | E.164 snapshot |
| `channel` | `channel` | `smallint` | `AlertChannel.code` |
| `kind` | `kind` | `smallint` | `AlertKind.code` (no 0 code) |
| `message` | `message` | `text` | exact text handed to the sender |
| `status` | `status` | `smallint` | `AlertStatus.code` |
| `retryCount` | `retry_count` | `int` | |
| `nextRetryAt` | `next_retry_at_ms` | `bigint` nullable | |
| `createdAt` | `created_at_ms` | `bigint` | |
| `lastAttemptAt` | `last_attempt_at_ms` | `bigint` nullable | |
| `sentAt` | `sent_at_ms` | `bigint` nullable | |
| `deliveredAt` | `delivered_at_ms` | `bigint` nullable | |
| `errorCode` | `error_code` | `text` nullable | |
| `errorMessage` | `error_message` | `text` nullable | |
| `updatedAt` | `updated_at_ms` | `bigint` | LWW |
| `deletedAt` | `deleted_at_ms` | `bigint` nullable | tombstone |
| — | `user_id` | `uuid` | cloud-only |
| — | `server_updated_at` | `timestamptz` | cloud-only |

## `profiles` — cloud-only, no Dart model

There is no local `Profile` model in Phase 1–5. The row is created by the
`on_auth_user_created` trigger from the auth user's `display_name` metadata.
Restore can read `display_name` if needed; `AppSettings.userDisplayName`
remains the app-facing value.

| SQL column | Type | Notes |
|---|---|---|
| `user_id` | `uuid` PK | `auth.users.id` |
| `display_name` | `text` | from sign-up metadata |
| `created_at` | `timestamptz` | |
| `server_updated_at` | `timestamptz` | server trigger |

## Enum code tables

These are the only values the mapper may write. Never map by enum name, and
never reorder or reuse a code.

| Enum | SQL columns | Codes |
|---|---|---|
| `TripStatus` | `trips.status` | unknown 0, active 1, completed 2, interrupted 3 |
| `EventClass` | `accidents.event_class` | unknown 0, nearMiss 1, crash 2, manualSos 3 |
| `Severity` | `accidents.severity` | unknown 0, minor 1, moderate 2, severe 3 |
| `DetectionSource` | `accidents.detection_source` | unknown 0, aiCnn 1, aiRf 2, manualSos 3, testButton 4 |
| `LocationSource` | `accidents.location_source` | none 0, fresh 1, lastKnown 2 |
| `AccidentStatus` | `accidents.status` | unknown 0, loggedOnly 1, detected 2, countdown 3, cancelled 4, alertTriggered 5, resolved 6, expired 7 |
| `TriggerReason` | `accidents.trigger_reason` | none 0, countdownExpired 1, immediatePolicy 2, manualSos 3, recoveryAfterRestart 4 |
| `AlertSummary` | `accidents.alert_summary` | none 0, pending 1, partial 2, sent 3, failed 4 |
| `AlertChannel` | `emergency_alerts.channel` | unknown 0, sms 1, call 2, internet 3 |
| `AlertKind` | `emergency_alerts.kind` | initial 1, cancellation 2, update 3 (no unknown; fall back to initial) |
| `AlertStatus` | `emergency_alerts.status` | unknown 0, queued 1, sending 2, sentToCarrier 3, delivered 4, failed 5, cancelled 6, abandoned 7 |
| `AlertPolicy` | `app_settings.alert_policy` | countdownAlways 1, immediateOnHighConfidence 2 (no unknown; fall back to countdownAlways) |
| `LogLevel` | not synced | info 1, warning 2, error 3 |

## Intentionally not synced

These have no cloud tables/columns (see `docs/03` and `docs/06` §3):

- `AppSettings.debugLogging`
- `LogEntry` (typeId 6)
- `DebugWindow` (typeId 7)
- `Meta` keys and sync watermarks (`ownerUserId`, `lastPushAtMs`,
  `lastPullCursor`, `lastFullRestoreAt`, `lastSyncOkAt`)
- native snapshot/outbox files (device-specific)

## SQL follow-up migration

One mismatch was found:

- `accidents.reference_code` was created as `text` (nullable) in
  `0001_init.sql`, but `Accident.referenceCode` is a non-nullable `String` that
  the constructor always fills via `referenceCodeFor(id)`.

`0001_init.sql` had already been applied to the live project, so it is **not
edited**. `supabase/migrations/0002_reference_code_not_null.sql` applies the
fix forward:

```sql
alter table public.accidents
  alter column reference_code set not null;
```

Run `0002` on the live project after `0001`. No other field/type mismatches were
found. Defaults, RLS, and triggers are unchanged.
