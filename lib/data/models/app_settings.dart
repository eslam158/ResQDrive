import 'package:hive_ce/hive_ce.dart';

import '../enums/enums.dart';
import '../util/time.dart';

part 'app_settings.g.dart';

const Object _unset = Object();

/// Singleton app settings (typeId 1, key `app_settings`).
///
/// Field indices are fixed by docs/03_DATA_MODELS.md. Never reorder or reuse
/// an index; append new fields with the next free index.
@HiveType(typeId: 1)
class AppSettings {
  AppSettings({
    this.countdownSec = 10,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.automaticMonitoring = false,
    this.alertPolicy = AlertPolicy.countdownAlways,
    this.detectionThreshold = 0.70,
    this.immediateAlertThreshold = 0.90,
    this.gpsFreshFixTimeoutSec = 5,
    this.maxRetries = 8,
    this.sendCancellationUpdate = true,
    this.userDisplayName,
    this.isDarkMode = true,
    this.languageCode = 'ar',
    this.debugLogging = false,
    this.onboardingCompleted = false,
    int? updatedAt,
    this.emergencyConsentAccepted = false,
    this.emergencyConsentAcceptedAtMs,
    this.emergencyConsentVersion,
    this.locationSharingConsentAccepted = false,
    this.locationSharingConsentAcceptedAtMs,
    this.autoCallEmergency = false,
  }) : updatedAt = updatedAt ?? nowMs();

  @HiveField(0)
  final int countdownSec;

  @HiveField(1)
  final bool soundEnabled;

  @HiveField(2)
  final bool vibrationEnabled;

  @HiveField(3)
  final bool automaticMonitoring;

  @HiveField(4)
  final AlertPolicy alertPolicy;

  @HiveField(5)
  final double detectionThreshold;

  @HiveField(6)
  final double immediateAlertThreshold;

  @HiveField(7)
  final int gpsFreshFixTimeoutSec;

  @HiveField(8)
  final int maxRetries;

  @HiveField(9)
  final bool sendCancellationUpdate;

  @HiveField(10)
  final String? userDisplayName;

  @HiveField(11)
  final bool isDarkMode;

  @HiveField(12)
  final String languageCode;

  @HiveField(13)
  final bool debugLogging;

  @HiveField(14)
  final bool onboardingCompleted;

  /// Sync field. Set by the repository on every write.
  @HiveField(15)
  final int updatedAt;

  /// User explicitly confirmed emergency notifications may be prepared/sent via
  /// supported channels. This is app-side consent, not recipient consent.
  @HiveField(16)
  final bool emergencyConsentAccepted;

  @HiveField(17)
  final int? emergencyConsentAcceptedAtMs;

  @HiveField(18)
  final String? emergencyConsentVersion;

  @HiveField(19)
  final bool locationSharingConsentAccepted;

  @HiveField(20)
  final int? locationSharingConsentAcceptedAtMs;

  /// Dial the emergency number (123) automatically when the countdown expires
  /// on a real detected crash. Off by default: an automatic call to emergency
  /// services is a real-world action and a false detection would dispatch one.
  @HiveField(21)
  final bool autoCallEmergency;

  /// Countdown is clamped to the product range 5�?"30 seconds.
  int get safeCountdownSec => countdownSec.clamp(5, 30);

  AppSettings copyWith({
    int? countdownSec,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? automaticMonitoring,
    AlertPolicy? alertPolicy,
    double? detectionThreshold,
    double? immediateAlertThreshold,
    int? gpsFreshFixTimeoutSec,
    int? maxRetries,
    bool? sendCancellationUpdate,
    Object? userDisplayName = _unset,
    bool? isDarkMode,
    String? languageCode,
    bool? debugLogging,
    bool? onboardingCompleted,
    int? updatedAt,
    bool? emergencyConsentAccepted,
    Object? emergencyConsentAcceptedAtMs = _unset,
    Object? emergencyConsentVersion = _unset,
    bool? locationSharingConsentAccepted,
    Object? locationSharingConsentAcceptedAtMs = _unset,
    bool? autoCallEmergency,
  }) =>
      AppSettings(
        countdownSec: countdownSec ?? this.countdownSec,
        soundEnabled: soundEnabled ?? this.soundEnabled,
        vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
        automaticMonitoring: automaticMonitoring ?? this.automaticMonitoring,
        alertPolicy: alertPolicy ?? this.alertPolicy,
        detectionThreshold: detectionThreshold ?? this.detectionThreshold,
        immediateAlertThreshold:
            immediateAlertThreshold ?? this.immediateAlertThreshold,
        gpsFreshFixTimeoutSec:
            gpsFreshFixTimeoutSec ?? this.gpsFreshFixTimeoutSec,
        maxRetries: maxRetries ?? this.maxRetries,
        sendCancellationUpdate:
            sendCancellationUpdate ?? this.sendCancellationUpdate,
        userDisplayName: identical(userDisplayName, _unset)
            ? this.userDisplayName
            : userDisplayName as String?,
        isDarkMode: isDarkMode ?? this.isDarkMode,
        languageCode: languageCode ?? this.languageCode,
        debugLogging: debugLogging ?? this.debugLogging,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
        updatedAt: updatedAt ?? this.updatedAt,
        emergencyConsentAccepted:
            emergencyConsentAccepted ?? this.emergencyConsentAccepted,
        emergencyConsentAcceptedAtMs:
            identical(emergencyConsentAcceptedAtMs, _unset)
                ? this.emergencyConsentAcceptedAtMs
                : emergencyConsentAcceptedAtMs as int?,
        emergencyConsentVersion: identical(emergencyConsentVersion, _unset)
            ? this.emergencyConsentVersion
            : emergencyConsentVersion as String?,
        locationSharingConsentAccepted: locationSharingConsentAccepted ??
            this.locationSharingConsentAccepted,
        locationSharingConsentAcceptedAtMs:
            identical(locationSharingConsentAcceptedAtMs, _unset)
                ? this.locationSharingConsentAcceptedAtMs
                : locationSharingConsentAcceptedAtMs as int?,
        autoCallEmergency: autoCallEmergency ?? this.autoCallEmergency,
      );
}
