import '../../data/db/storage_keys.dart';
import '../../data/enums/enums.dart';
import '../../data/models/models.dart';
import '../../data/repositories/sync_store.dart';

/// The only place that knows the Dart ↔ Postgres field mapping.
///
/// It follows `docs/SUPABASE_MAPPING.md` exactly: snake_case columns, epoch-ms
/// times with a `_ms` suffix, enum `.code` ints, and no `user_id` /
/// `server_updated_at` (both are owned by Supabase).
class SyncMapper {
  SyncMapper._();

  static const String userIdColumn = 'user_id';
  static const String serverUpdatedAtColumn = 'server_updated_at';

  // ---------------------------------------------------------------------------
  // Generic helpers
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> toRow(String table, Object model) {
    switch (table) {
      case SyncTables.settings:
        return settingsToRow(model as AppSettings);
      case SyncTables.contacts:
        return contactToRow(model as EmergencyContact);
      case SyncTables.accidents:
        return accidentToRow(model as Accident);
      case SyncTables.alerts:
        return alertToRow(model as EmergencyAlert);
      case SyncTables.trips:
        return tripToRow(model as Trip);
      default:
        throw ArgumentError.value(table, 'table', 'Unknown sync table');
    }
  }

  static Object fromRow(String table, Map<String, dynamic> row) {
    switch (table) {
      case SyncTables.settings:
        return settingsFromRow(row);
      case SyncTables.contacts:
        return contactFromRow(row);
      case SyncTables.accidents:
        return accidentFromRow(row);
      case SyncTables.alerts:
        return alertFromRow(row);
      case SyncTables.trips:
        return tripFromRow(row);
      default:
        throw ArgumentError.value(table, 'table', 'Unknown sync table');
    }
  }

  /// Local Hive key for a cloud row. Settings is a singleton.
  static String rowId(String table, Map<String, dynamic> row) {
    if (table == SyncTables.settings) return SettingsKeys.singleton;
    return row['id']?.toString() ?? '';
  }

  /// LWW value sent by the client.
  static int remoteUpdatedAt(Map<String, dynamic> row) =>
      _int(row['updated_at_ms']) ?? 0;

  /// Pull cursor value. Postgres returns `timestamptz` as an ISO string.
  static String? serverUpdatedAt(Map<String, dynamic> row) {
    final value = row[serverUpdatedAtColumn];
    if (value == null) return null;
    return value.toString();
  }

  static bool isTombstone(Map<String, dynamic> row) =>
      row['deleted_at_ms'] != null;

  // ---------------------------------------------------------------------------
  // AppSettings
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> settingsToRow(AppSettings settings) =>
      <String, dynamic>{
        'countdown_sec': settings.countdownSec,
        'sound_enabled': settings.soundEnabled,
        'vibration_enabled': settings.vibrationEnabled,
        'automatic_monitoring': settings.automaticMonitoring,
        'alert_policy': settings.alertPolicy.code,
        'detection_threshold': settings.detectionThreshold,
        'immediate_alert_threshold': settings.immediateAlertThreshold,
        'gps_fresh_fix_timeout_sec': settings.gpsFreshFixTimeoutSec,
        'max_retries': settings.maxRetries,
        'send_cancellation_update': settings.sendCancellationUpdate,
        'user_display_name': settings.userDisplayName,
        'is_dark_mode': settings.isDarkMode,
        'language_code': settings.languageCode,
        'onboarding_completed': settings.onboardingCompleted,
        'updated_at_ms': settings.updatedAt,
        // debugLogging is intentionally not synced (device-local).
      };

  static AppSettings settingsFromRow(Map<String, dynamic> row) => AppSettings(
        countdownSec: _int(row['countdown_sec']) ?? 10,
        soundEnabled: _bool(row['sound_enabled'], fallback: true),
        vibrationEnabled: _bool(row['vibration_enabled'], fallback: true),
        automaticMonitoring: _bool(row['automatic_monitoring']),
        alertPolicy: AlertPolicy.fromCode(_int(row['alert_policy'])),
        detectionThreshold: _double(row['detection_threshold']) ?? 0.70,
        immediateAlertThreshold:
            _double(row['immediate_alert_threshold']) ?? 0.90,
        gpsFreshFixTimeoutSec: _int(row['gps_fresh_fix_timeout_sec']) ?? 5,
        maxRetries: _int(row['max_retries']) ?? 8,
        sendCancellationUpdate:
            _bool(row['send_cancellation_update'], fallback: true),
        userDisplayName: _string(row['user_display_name']),
        isDarkMode: _bool(row['is_dark_mode'], fallback: true),
        languageCode: _string(row['language_code']) ?? 'ar',
        onboardingCompleted: _bool(row['onboarding_completed']),
        // debugLogging is device-local; never overwrite it from the cloud.
        updatedAt: _int(row['updated_at_ms']) ?? 0,
      );

  // ---------------------------------------------------------------------------
  // EmergencyContact
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> contactToRow(EmergencyContact contact) =>
      <String, dynamic>{
        'id': contact.id,
        'name': contact.name,
        'phone_e164': contact.phoneE164,
        'phone_display': contact.phoneDisplay,
        'priority': contact.priority,
        'is_active': contact.isActive,
        'relationship': contact.relationship,
        'created_at_ms': contact.createdAt,
        'updated_at_ms': contact.updatedAt,
        'deleted_at_ms': contact.deletedAt,
      };

  static EmergencyContact contactFromRow(Map<String, dynamic> row) {
    final id = _string(row['id']) ?? '';
    return EmergencyContact(
      id: id,
      name: _string(row['name']) ?? '',
      phoneE164: _string(row['phone_e164']) ?? '',
      phoneDisplay: _string(row['phone_display']) ?? '',
      priority: _int(row['priority']) ?? 1,
      isActive: _bool(row['is_active'], fallback: true),
      relationship: _string(row['relationship']),
      createdAt: _int(row['created_at_ms']) ?? 0,
      updatedAt: _int(row['updated_at_ms']) ?? 0,
      deletedAt: _int(row['deleted_at_ms']),
    );
  }

  // ---------------------------------------------------------------------------
  // Trip
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> tripToRow(Trip trip) => <String, dynamic>{
        'id': trip.id,
        'started_at_ms': trip.startedAt,
        'ended_at_ms': trip.endedAt,
        'start_lat': trip.startLat,
        'start_lng': trip.startLng,
        'end_lat': trip.endLat,
        'end_lng': trip.endLng,
        'last_lat': trip.lastLat,
        'last_lng': trip.lastLng,
        'last_checkpoint_at_ms': trip.lastCheckpointAt,
        'distance_m': trip.distanceM,
        'max_speed_mps': trip.maxSpeedMps,
        'accident_count': trip.accidentCount,
        'status': trip.status.code,
        'updated_at_ms': trip.updatedAt,
        'deleted_at_ms': trip.deletedAt,
      };

  static Trip tripFromRow(Map<String, dynamic> row) => Trip(
        id: _string(row['id']) ?? '',
        startedAt: _int(row['started_at_ms']) ?? 0,
        endedAt: _int(row['ended_at_ms']),
        startLat: _double(row['start_lat']),
        startLng: _double(row['start_lng']),
        endLat: _double(row['end_lat']),
        endLng: _double(row['end_lng']),
        lastLat: _double(row['last_lat']),
        lastLng: _double(row['last_lng']),
        lastCheckpointAt: _int(row['last_checkpoint_at_ms']),
        distanceM: _double(row['distance_m']) ?? 0,
        maxSpeedMps: _double(row['max_speed_mps']) ?? 0,
        accidentCount: _int(row['accident_count']) ?? 0,
        status: TripStatus.fromCode(_int(row['status'])),
        updatedAt: _int(row['updated_at_ms']) ?? 0,
        deletedAt: _int(row['deleted_at_ms']),
      );

  // ---------------------------------------------------------------------------
  // Accident
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> accidentToRow(Accident accident) =>
      <String, dynamic>{
        'id': accident.id,
        'trip_id': accident.tripId,
        'detected_at_ms': accident.detectedAt,
        'event_class': accident.eventClass.code,
        'confidence': accident.confidence,
        'severity': accident.severity.code,
        'model_name': accident.modelName,
        'model_version': accident.modelVersion,
        'detection_source': accident.detectionSource.code,
        'peak_accel_g': accident.peakAccelG,
        'lat': accident.lat,
        'lng': accident.lng,
        'location_accuracy_m': accident.locationAccuracyM,
        'location_timestamp_ms': accident.locationTimestamp,
        'location_source': accident.locationSource.code,
        'speed_mps': accident.speedMps,
        'status': accident.status.code,
        'trigger_reason': accident.triggerReason.code,
        'countdown_sec': accident.countdownSec,
        'countdown_started_at_ms': accident.countdownStartedAt,
        'cancelled_at_ms': accident.cancelledAt,
        'alert_triggered_at_ms': accident.alertTriggeredAt,
        'resolved_at_ms': accident.resolvedAt,
        'alert_summary': accident.alertSummary.code,
        'repeat_count': accident.repeatCount,
        'reference_code': accident.referenceCode,
        'updated_at_ms': accident.updatedAt,
        'deleted_at_ms': accident.deletedAt,
      };

  static Accident accidentFromRow(Map<String, dynamic> row) {
    final id = _string(row['id']) ?? '';
    return Accident(
      id: id,
      tripId: _string(row['trip_id']),
      detectedAt: _int(row['detected_at_ms']) ?? 0,
      eventClass: EventClass.fromCode(_int(row['event_class'])),
      confidence: _double(row['confidence']) ?? 0,
      severity: Severity.fromCode(_int(row['severity'])),
      modelName: _string(row['model_name']),
      modelVersion: _string(row['model_version']),
      detectionSource:
          DetectionSource.fromCode(_int(row['detection_source'])),
      peakAccelG: _double(row['peak_accel_g']),
      lat: _double(row['lat']),
      lng: _double(row['lng']),
      locationAccuracyM: _double(row['location_accuracy_m']),
      locationTimestamp: _int(row['location_timestamp_ms']),
      locationSource: LocationSource.fromCode(_int(row['location_source'])),
      speedMps: _double(row['speed_mps']),
      status: AccidentStatus.fromCode(_int(row['status'])),
      triggerReason: TriggerReason.fromCode(_int(row['trigger_reason'])),
      countdownSec: _int(row['countdown_sec']),
      countdownStartedAt: _int(row['countdown_started_at_ms']),
      cancelledAt: _int(row['cancelled_at_ms']),
      alertTriggeredAt: _int(row['alert_triggered_at_ms']),
      resolvedAt: _int(row['resolved_at_ms']),
      alertSummary: AlertSummary.fromCode(_int(row['alert_summary'])),
      repeatCount: _int(row['repeat_count']) ?? 0,
      referenceCode:
          _string(row['reference_code']) ?? Accident.referenceCodeFor(id),
      updatedAt: _int(row['updated_at_ms']) ?? 0,
      deletedAt: _int(row['deleted_at_ms']),
    );
  }

  // ---------------------------------------------------------------------------
  // EmergencyAlert
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> alertToRow(EmergencyAlert alert) =>
      <String, dynamic>{
        'id': alert.id,
        'accident_id': alert.accidentId,
        'contact_id': alert.contactId,
        'contact_name_snapshot': alert.contactNameSnapshot,
        'phone_snapshot': alert.phoneSnapshot,
        'channel': alert.channel.code,
        'kind': alert.kind.code,
        'message': alert.message,
        'status': alert.status.code,
        'retry_count': alert.retryCount,
        'next_retry_at_ms': alert.nextRetryAt,
        'created_at_ms': alert.createdAt,
        'last_attempt_at_ms': alert.lastAttemptAt,
        'sent_at_ms': alert.sentAt,
        'delivered_at_ms': alert.deliveredAt,
        'error_code': alert.errorCode,
        'error_message': alert.errorMessage,
        'updated_at_ms': alert.updatedAt,
        'deleted_at_ms': alert.deletedAt,
      };

  static EmergencyAlert alertFromRow(Map<String, dynamic> row) =>
      EmergencyAlert(
        id: _string(row['id']) ?? '',
        accidentId: _string(row['accident_id']) ?? '',
        contactId: _string(row['contact_id']) ?? '',
        contactNameSnapshot: _string(row['contact_name_snapshot']) ?? '',
        phoneSnapshot: _string(row['phone_snapshot']) ?? '',
        channel: AlertChannel.fromCode(_int(row['channel'])),
        kind: AlertKind.fromCode(_int(row['kind'])),
        message: _string(row['message']) ?? '',
        status: AlertStatus.fromCode(_int(row['status'])),
        retryCount: _int(row['retry_count']) ?? 0,
        nextRetryAt: _int(row['next_retry_at_ms']),
        createdAt: _int(row['created_at_ms']) ?? 0,
        lastAttemptAt: _int(row['last_attempt_at_ms']),
        sentAt: _int(row['sent_at_ms']),
        deliveredAt: _int(row['delivered_at_ms']),
        errorCode: _string(row['error_code']),
        errorMessage: _string(row['error_message']),
        updatedAt: _int(row['updated_at_ms']) ?? 0,
        deletedAt: _int(row['deleted_at_ms']),
      );

  // ---------------------------------------------------------------------------
  // PostgREST value helpers
  // ---------------------------------------------------------------------------

  static int? _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static double? _double(Object? value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static bool _bool(Object? value, {bool fallback = false}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.toLowerCase();
      if (normalized == 'true' || normalized == 't') return true;
      if (normalized == 'false' || normalized == 'f') return false;
    }
    return fallback;
  }

  static String? _string(Object? value) {
    if (value == null) return null;
    final text = value.toString();
    return text.isEmpty ? null : text;
  }
}
