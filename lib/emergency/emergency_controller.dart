import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/data.dart';
import '../data/util/phone_normalizer.dart';
import '../features/system_test/simulated_alert_sender.dart';
import '../services/native_bridge.dart';
import 'emergency_message_builder.dart';
import 'location_model.dart';
import 'location_service.dart';
import 'phone_caller.dart';
import 'sms_launcher.dart';
import 'sms_sender.dart';

const Object _notSet = Object();

class EmergencyActionResult {
  const EmergencyActionResult._(this.outcome, {this.message, this.alertId});

  final EmergencyActionOutcome outcome;
  final String? message;
  final String? alertId;

  bool get isCompleted => outcome == EmergencyActionOutcome.completed;
  bool get isAlreadyCompleted =>
      outcome == EmergencyActionOutcome.alreadyCompleted;

  const EmergencyActionResult.completed({String? message, String? alertId})
      : this._(EmergencyActionOutcome.completed,
            message: message, alertId: alertId);
  const EmergencyActionResult.alreadyCompleted({String? message})
      : this._(EmergencyActionOutcome.alreadyCompleted, message: message);
  const EmergencyActionResult.tooLate({String? message})
      : this._(EmergencyActionOutcome.tooLate, message: message);
  const EmergencyActionResult.conflict({String? message})
      : this._(EmergencyActionOutcome.conflict, message: message);
  const EmergencyActionResult.unavailable({String? message})
      : this._(EmergencyActionOutcome.unavailable, message: message);
  const EmergencyActionResult.failed({String? message})
      : this._(EmergencyActionOutcome.failed, message: message);
}

class _FrozenRecipient {
  const _FrozenRecipient({
    required this.contactId,
    required this.name,
    required this.phoneE164,
    required this.languageCode,
  });

  final String contactId;
  final String name;
  final String phoneE164;
  final String languageCode;
}

enum EmergencyPhase {
  idle,
  preparing,
  countdown,
  awaitingConfirmation,
  cancelled,
  helpConfirmed,
  completed,
  error,
}

enum EmergencyActionOutcome {
  completed,
  alreadyCompleted,
  tooLate,
  conflict,
  unavailable,
  failed,
}

/// Immutable snapshot of everything the UI needs to render the emergency flow.
class EmergencyUiState {
  const EmergencyUiState({
    required this.phase,
    this.accident,
    this.message,
    this.remainingSeconds = 0,
    this.errorMessage,
    this.note,
    this.contacts = const <EmergencyContact>[],
    this.selectedContactIds = const <String>{},
    this.alerts = const <EmergencyAlert>[],
    this.usingLastKnownLocation = false,
  });

  const EmergencyUiState.initial() : this(phase: EmergencyPhase.idle);

  final EmergencyPhase phase;
  final Accident? accident;
  final String? message;
  final int remainingSeconds;
  final String? errorMessage;
  final String? note;
  final List<EmergencyContact> contacts;
  final Set<String> selectedContactIds;
  final List<EmergencyAlert> alerts;
  final bool usingLastKnownLocation;

  bool get isActive =>
      phase == EmergencyPhase.preparing ||
      phase == EmergencyPhase.countdown ||
      phase == EmergencyPhase.awaitingConfirmation ||
      phase == EmergencyPhase.helpConfirmed;

  bool get isCountdown =>
      phase == EmergencyPhase.preparing || phase == EmergencyPhase.countdown;

  bool get canCancel =>
      phase == EmergencyPhase.preparing ||
      phase == EmergencyPhase.countdown ||
      phase == EmergencyPhase.awaitingConfirmation;

  bool get canConfirmHelp =>
      phase == EmergencyPhase.countdown ||
      phase == EmergencyPhase.awaitingConfirmation;

  bool get canComplete =>
      phase == EmergencyPhase.awaitingConfirmation ||
      phase == EmergencyPhase.helpConfirmed;

  bool get isSimulated =>
      accident?.detectionSource == DetectionSource.testButton;

  EmergencyUiState copyWith({
    EmergencyPhase? phase,
    Object? accident = _notSet,
    Object? message = _notSet,
    int? remainingSeconds,
    Object? errorMessage = _notSet,
    Object? note = _notSet,
    List<EmergencyContact>? contacts,
    Set<String>? selectedContactIds,
    List<EmergencyAlert>? alerts,
    bool? usingLastKnownLocation,
  }) {
    return EmergencyUiState(
      phase: phase ?? this.phase,
      accident:
          identical(accident, _notSet) ? this.accident : accident as Accident?,
      message: identical(message, _notSet) ? this.message : message as String?,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      errorMessage: identical(errorMessage, _notSet)
          ? this.errorMessage
          : errorMessage as String?,
      note: identical(note, _notSet) ? this.note : note as String?,
      contacts: contacts ?? this.contacts,
      selectedContactIds: selectedContactIds ?? this.selectedContactIds,
      alerts: alerts ?? this.alerts,
      usingLastKnownLocation:
          usingLastKnownLocation ?? this.usingLastKnownLocation,
    );
  }
}

/// Coordinates the whole emergency flow on top of the local database:
///
/// * native crash event -> accident record -> countdown -> alerts,
/// * the Settings-driven alert policy (countdown vs immediate),
/// * simulated System Test alerts,
/// * manual SMS composer hand-off.
///
/// Kotlin remains the only source of crash detection; this class never tries to
/// re-detect an impact.
class EmergencyController {
  EmergencyController({
    required this.localData,
    LocationService? locationService,
    SmsLauncher? smsLauncher,
    SmsSender? smsSender,
    PhoneCaller? phoneCaller,
    NativeBridge? nativeBridge,
    EmergencyMessageBuilder? messageBuilder,
    this.onStateChanged,
  })  : locationService = locationService ?? LocationService(),
        smsLauncher = smsLauncher ?? const UrlLauncherSmsLauncher(),
        smsSender = smsSender ?? const NativeSmsSender(),
        phoneCaller = phoneCaller ?? const NativePhoneCaller(),
        nativeBridge = nativeBridge ?? NativeBridge.instance,
        _messageBuilder = messageBuilder {
    final active = localData.contacts.activeOrdered();
    _selectedContactIds.addAll(active.map((c) => c.id));
    _state = const EmergencyUiState.initial().copyWith(
      contacts: active,
      selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
    );
  }

  final LocalData localData;
  final LocationService locationService;
  final SmsLauncher smsLauncher;
  final SmsSender smsSender;
  final PhoneCaller phoneCaller;
  final NativeBridge nativeBridge;
  final EmergencyMessageBuilder? _messageBuilder;
  final void Function(EmergencyUiState state)? onStateChanged;

  EmergencyUiState _state = const EmergencyUiState.initial();
  Timer? _ticker;
  String? _accidentId;
  bool _simulated = false;
  bool _busy = false;
  bool _disposed = false;
  String? _note;
  final Set<String> _selectedContactIds = <String>{};
  final Set<String> _seenNativeEvents = <String>{};
  Future<void> _opQueue = Future<void>.value();
  List<_FrozenRecipient> _frozenRecipients = const <_FrozenRecipient>[];
  int _incidentGeneration = 0;
  DateTime? _countdownDeadline;

  /// The GPS capture started when the incident began. Kept so the send can give
  /// it a short window instead of racing it.
  Future<void>? _locationCapture;

  /// One automatic emergency call per incident, never more.
  bool _calledForIncident = false;

  EmergencyUiState get state => _state;

  List<EmergencyAlert> get pendingAlerts =>
      _state.alerts.where((alert) => alert.isPending).toList(growable: false);

  /// Starts the Phase 10 System Test. Records a real accident with
  /// `detectionSource = testButton` and sends only simulated alerts.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.catchError((_) {}).then((_) async {
      if (_disposed) {
        completer.completeError(StateError('EmergencyController is disposed'));
        return;
      }
      try {
        completer.complete(await action());
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<bool> startTest() {
    if (_disposed || _state.isActive || _busy) return Future<bool>.value(false);
    return _enqueue(() => _start(
          const DetectionResult(
            eventClass: EventClass.crash,
            confidence: 1.0,
            severity: Severity.severe,
            detectionSource: DetectionSource.testButton,
          ),
          captureLocation: false,
          simulated: true,
        ));
  }

  /// Called for every `crash` event coming from the Kotlin monitoring service.
  Future<bool> startFromNative(Map<String, dynamic> event) async {
    if (_disposed) return false;
    final dedupeKey = _nativeEventDedupeKey(event);
    if (dedupeKey != null) {
      if (_seenNativeEvents.contains(dedupeKey)) return false;
      // Reserve key before async work; remove only if we reject as a no-op duplicate.
      _seenNativeEvents.add(dedupeKey);
    }
    if (_state.isActive || _busy) {
      // Keep key when active incident exists (duplicate/replay of same event).
      return false;
    }

    // The AI verdict for this impact (sent by Kotlin even when the rules raised the alert).
    final modelCrashProb = _num(event['modelCrashProbability']);
    final modelSaidCrash = event['modelLabel'] == 'CRASH';
    final confidence = (_num(event['crashProbability']) ??
            _num(event['confidence']) ??
            // rules raised the alert: if the AI agrees keep its probability, otherwise the
            // rules default (a low AI probability must not downgrade a rule-confirmed crash).
            (modelSaidCrash ? modelCrashProb : null) ??
            0.9)
        .clamp(0.0, 1.0)
        .toDouble();
    final timestamp = _num(event['timestamp'])?.toInt();
    final lat = _num(event['lat']);
    final lng = _num(event['lon']) ?? _num(event['lng']);
    final accuracy = _num(event['accuracyM']) ?? _num(event['accuracy']);
    final speedKmh = _num(event['speedKmh']);
    final detectionSource = (event['source'] == 'model' || modelSaidCrash)
        ? DetectionSource.aiCnn
        : DetectionSource.unknown;

    GpsFix? fix;
    if (lat != null && lng != null && _validCoordinates(lat, lng)) {
      fix = GpsFix(
        lat: lat,
        lng: lng,
        accuracyM: accuracy ?? 0,
        timestampMs: timestamp ?? DateTime.now().millisecondsSinceEpoch,
        speedMps: speedKmh == null ? null : speedKmh / 3.6,
        source: LocationSource.fresh,
      );
    }

    final started = await _enqueue(() => _start(
          DetectionResult(
            eventClass: EventClass.crash,
            confidence: confidence,
            severity: Severity.severe,
            detectionSource: detectionSource,
            modelName: event['model'] as String?,
          ),
          fix: fix,
          captureLocation: fix == null,
          simulated: false,
        ));
    if (!started && dedupeKey != null && !_state.isActive) {
      // Allow a future valid event if this one was rejected before incident creation.
      _seenNativeEvents.remove(dedupeKey);
    }
    return started;
  }

  Future<bool> _start(
    DetectionResult result, {
    GpsFix? fix,
    required bool captureLocation,
    required bool simulated,
  }) async {
    if (_disposed || _state.isActive || _busy) return false;
    _busy = true;
    _incidentGeneration++;
    final generation = _incidentGeneration;

    final active = localData.contacts.activeOrdered();
    _selectedContactIds.removeWhere(
      (id) => !active.any((c) => c.id == id),
    );
    if (_selectedContactIds.isEmpty) {
      _selectedContactIds.addAll(active.map((c) => c.id));
    }
    _frozenRecipients = _freezeRecipients();
    if (_frozenRecipients.isEmpty) {
      _busy = false;
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.error,
          errorMessage:
              'No emergency contacts configured. Add at least one contact before enabling monitoring/alerts.',
          contacts: active,
          selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
        ),
      );
      return false;
    }

    _setState(
      EmergencyUiState(
        phase: EmergencyPhase.preparing,
        note: _note,
        contacts: active,
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );

    try {
      final recorded = await localData.accidents.recordDetected(
        result,
        fix: fix,
      );
      if (generation != _incidentGeneration) return false;
      _accidentId = recorded.id;
      _calledForIncident = false;
      _simulated =
          simulated || result.detectionSource == DetectionSource.testButton;

      final settings = localData.settings.current;
      final countdown = settings.safeCountdownSec;
      final message = _buildMessage(recorded);

      final immediate = !_simulated &&
          settings.alertPolicy == AlertPolicy.immediateOnHighConfidence &&
          result.confidence >= settings.immediateAlertThreshold;

      if (immediate) {
        final triggered = await localData.accidents.markAlertTriggered(
          recorded.id,
          TriggerReason.immediatePolicy,
        );
        if (triggered) {
          // Start the fix before the alerts are built so the text that leaves
          // the phone can carry the location.
          if (captureLocation) _startLocationCapture(recorded.id);
          await _createAndSendAlerts();
          final latest = localData.accidents.byId(recorded.id) ?? recorded;
          _setState(
            _state.copyWith(
              phase: EmergencyPhase.awaitingConfirmation,
              remainingSeconds: 0,
              accident: latest,
              message: message,
            ),
          );
          return true;
        }
      }

      final started = await localData.accidents.markCountdownStarted(
        recorded.id,
        countdown,
      );

      if (!started) {
        // A repeat impact inside the 60 s cooldown merged into an accident that
        // is already running, or the record moved on while we waited.
        final current = localData.accidents.byId(recorded.id);
        if (current == null) {
          _fail(StateError('The accident record disappeared.'));
          return false;
        }
        if (current.status == AccidentStatus.alertTriggered ||
            current.status == AccidentStatus.resolved) {
          _setState(
            _state.copyWith(
              phase: current.status == AccidentStatus.resolved
                  ? EmergencyPhase.completed
                  : EmergencyPhase.awaitingConfirmation,
              accident: current,
              message: _buildMessage(current),
              alerts: localData.alerts.forAccident(current.id),
            ),
          );
          return true;
        }
        if (current.status == AccidentStatus.countdown) {
          final remaining = _remainingFrom(current, countdown);
          _startTicker(remaining);
          _setState(
            _state.copyWith(
              phase: EmergencyPhase.countdown,
              accident: current,
              message: _buildMessage(current),
              remainingSeconds: remaining,
            ),
          );
          if (captureLocation) _startLocationCapture(current.id);
          return true;
        }
        _fail(StateError('Could not start the countdown.'));
        return false;
      }

      final latest = localData.accidents.byId(recorded.id) ?? recorded;
      _startTicker(countdown);
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.countdown,
          accident: latest,
          message: message,
          remainingSeconds: countdown,
        ),
      );
      if (captureLocation) _startLocationCapture(recorded.id);
      return true;
    } catch (error) {
      _fail(error);
      return false;
    } finally {
      _busy = false;
    }
  }

  /// The user pressed "Confirm Help": stop waiting and trigger immediately.
  Future<EmergencyActionResult> confirmHelp() async {
    return _enqueue(() async {
      final id = _accidentId;
      if (id == null) {
        return const EmergencyActionResult.unavailable(
            message: 'No active incident.');
      }
      final existing = localData.accidents.byId(id);
      if (existing == null) {
        return const EmergencyActionResult.unavailable(
            message: 'Incident not found.');
      }
      if (existing.status == AccidentStatus.cancelled ||
          existing.status == AccidentStatus.expired) {
        return const EmergencyActionResult.tooLate(
            message: 'Incident was cancelled/expired.');
      }
      if (existing.status == AccidentStatus.alertTriggered ||
          existing.status == AccidentStatus.resolved) {
        _setState(
          _state.copyWith(
            phase: existing.status == AccidentStatus.resolved
                ? EmergencyPhase.completed
                : EmergencyPhase.awaitingConfirmation,
            remainingSeconds: 0,
            accident: existing,
            alerts: localData.alerts.forAccident(id),
          ),
        );
        return const EmergencyActionResult.alreadyCompleted();
      }
      if (!_state.canConfirmHelp &&
          existing.status != AccidentStatus.detected &&
          existing.status != AccidentStatus.countdown) {
        return const EmergencyActionResult.tooLate(
            message: 'Cannot confirm help now.');
      }
      _busy = true;
      _ticker?.cancel();
      _ticker = null;
      _countdownDeadline = null;

      try {
        final triggered = await localData.accidents.markAlertTriggered(
          id,
          TriggerReason.manualSos,
        );
        if (triggered) {
          await _createAndSendAlerts();
        } else {
          final a = localData.accidents.byId(id);
          if (a?.status == AccidentStatus.cancelled) {
            return const EmergencyActionResult.tooLate(
                message: 'Incident was cancelled.');
          }
        }
        final latest = localData.accidents.byId(id);
        _setState(
          _state.copyWith(
            phase: EmergencyPhase.helpConfirmed,
            remainingSeconds: 0,
            accident: latest,
            alerts: localData.alerts.forAccident(id),
          ),
        );
        return EmergencyActionResult.completed(
          message: triggered
              ? 'Emergency confirmed.'
              : 'Emergency already confirmed.',
        );
      } catch (error) {
        _fail(error);
        return EmergencyActionResult.failed(message: error.toString());
      } finally {
        _busy = false;
      }
    });
  }

  /// "I am OK" before/after alerts were queued.
  Future<EmergencyActionResult> cancel() async {
    return _enqueue(() async {
      final id = _accidentId;
      if (id == null) {
        if (_state.phase == EmergencyPhase.cancelled ||
            _state.phase == EmergencyPhase.completed) {
          return const EmergencyActionResult.alreadyCompleted(
              message: 'Already cancelled.');
        }
        return const EmergencyActionResult.unavailable(
            message: 'No active incident.');
      }

      final accident = localData.accidents.byId(id);
      if (accident == null) {
        _accidentId = null;
        _setState(_state.copyWith(
            phase: EmergencyPhase.cancelled, remainingSeconds: 0));
        return const EmergencyActionResult.unavailable(
            message: 'Incident not found.');
      }

      final canCancelNow = _state.canCancel ||
          _state.phase == EmergencyPhase.helpConfirmed ||
          accident.status == AccidentStatus.detected ||
          accident.status == AccidentStatus.countdown ||
          accident.status == AccidentStatus.alertTriggered;
      if (!canCancelNow) {
        if (accident.status == AccidentStatus.cancelled ||
            accident.status == AccidentStatus.resolved ||
            _state.phase == EmergencyPhase.cancelled ||
            _state.phase == EmergencyPhase.completed) {
          return const EmergencyActionResult.alreadyCompleted(
              message: 'Already cancelled.');
        }
        return const EmergencyActionResult.tooLate(
            message: 'Cannot cancel now.');
      }

      _busy = true;
      _ticker?.cancel();
      _ticker = null;
      _countdownDeadline = null;

      try {
        await nativeBridge.stopAlarm();

        if (accident.status == AccidentStatus.detected ||
            accident.status == AccidentStatus.countdown) {
          final cancelled = await localData.accidents.cancel(id);
          await localData.alerts.cancelPendingFor(id);
          if (!cancelled) {
            final latest = localData.accidents.byId(id);
            if (latest?.status == AccidentStatus.alertTriggered) {
              return const EmergencyActionResult.tooLate(
                message: 'Countdown already ended; alerts were triggered.',
              );
            }
            if (latest?.status == AccidentStatus.cancelled ||
                latest?.status == AccidentStatus.resolved) {
              return const EmergencyActionResult.alreadyCompleted();
            }
          }
        } else if (accident.status == AccidentStatus.alertTriggered) {
          // Do not queue a false "cancellation SMS" after composer handoff has
          // already happened; the app cannot know whether the user sent it.
          final existing = localData.alerts.forAccident(id);
          final hasComposerHandoff = existing.any(
            (a) => a.status == AlertStatus.composerOpened,
          );
          final hasCarrierEvidence = existing.any(
            (a) =>
                a.status == AlertStatus.sentToCarrier ||
                a.status == AlertStatus.delivered,
          );
          await localData.alerts.cancelPendingFor(id);
          await localData.accidents.markResolved(id);
          if (!hasComposerHandoff &&
              hasCarrierEvidence &&
              localData.settings.current.sendCancellationUpdate) {
            await _createFollowUp(accident, AlertKind.cancellation);
          }
        } else if (accident.status == AccidentStatus.cancelled ||
            accident.status == AccidentStatus.resolved) {
          return const EmergencyActionResult.alreadyCompleted();
        } else {
          return const EmergencyActionResult.tooLate(
            message: 'Incident cannot be cancelled in its current state.',
          );
        }

        final latest = localData.accidents.byId(id);
        _setState(
          _state.copyWith(
            phase: EmergencyPhase.cancelled,
            remainingSeconds: 0,
            accident: latest,
            alerts: localData.alerts.forAccident(id),
          ),
        );
        _accidentId = null;
        return const EmergencyActionResult.completed(
            message: 'Incident cancelled.');
      } catch (error) {
        _fail(error);
        return EmergencyActionResult.failed(message: error.toString());
      } finally {
        _busy = false;
      }
    });
  }

  /// The user is safe after alerts went out: resolve and (optionally) tell the
  /// contacts that it was a false alarm.
  Future<EmergencyActionResult> complete() async {
    return _enqueue(() async {
      final id = _accidentId;
      if (id == null) {
        if (_state.phase == EmergencyPhase.completed ||
            _state.phase == EmergencyPhase.cancelled) {
          return const EmergencyActionResult.alreadyCompleted();
        }
        return const EmergencyActionResult.unavailable(
            message: 'No active incident.');
      }
      final accident = localData.accidents.byId(id);
      if (accident == null) {
        return const EmergencyActionResult.unavailable(
            message: 'Incident not found.');
      }
      final canCompleteNow = _state.canComplete ||
          accident.status == AccidentStatus.alertTriggered ||
          accident.status == AccidentStatus.countdown ||
          accident.status == AccidentStatus.detected;
      if (!canCompleteNow) {
        if (accident.status == AccidentStatus.resolved ||
            accident.status == AccidentStatus.cancelled) {
          return const EmergencyActionResult.alreadyCompleted();
        }
        return const EmergencyActionResult.tooLate(
            message: 'Cannot complete now.');
      }
      _busy = true;
      _ticker?.cancel();
      _ticker = null;
      _countdownDeadline = null;

      try {
        await localData.alerts.cancelPendingFor(id);
        if (accident.status == AccidentStatus.alertTriggered) {
          final existing = localData.alerts.forAccident(id);
          final hasComposerHandoff = existing.any(
            (a) => a.status == AlertStatus.composerOpened,
          );
          final hasCarrierEvidence = existing.any(
            (a) =>
                a.status == AlertStatus.sentToCarrier ||
                a.status == AlertStatus.delivered,
          );
          await localData.accidents.markResolved(id);
          if (!hasComposerHandoff &&
              hasCarrierEvidence &&
              localData.settings.current.sendCancellationUpdate) {
            await _createFollowUp(accident, AlertKind.cancellation);
          }
        } else if (accident.status == AccidentStatus.countdown ||
            accident.status == AccidentStatus.detected) {
          final cancelled = await localData.accidents.cancel(id);
          if (!cancelled) {
            final latest = localData.accidents.byId(id);
            if (latest?.status == AccidentStatus.alertTriggered) {
              return const EmergencyActionResult.tooLate(
                message: 'Countdown already ended; alerts were triggered.',
              );
            }
          }
        } else if (accident.status == AccidentStatus.cancelled ||
            accident.status == AccidentStatus.resolved) {
          return const EmergencyActionResult.alreadyCompleted();
        } else {
          return const EmergencyActionResult.tooLate(
            message: 'Incident cannot be completed in its current state.',
          );
        }
        final latest = localData.accidents.byId(id);
        _setState(
          _state.copyWith(
            phase: EmergencyPhase.completed,
            remainingSeconds: 0,
            accident: latest,
            alerts: localData.alerts.forAccident(id),
          ),
        );
        _accidentId = null;
        return const EmergencyActionResult.completed(message: 'Marked safe.');
      } catch (error) {
        _fail(error);
        return EmergencyActionResult.failed(message: error.toString());
      } finally {
        _busy = false;
      }
    });
  }

  Future<void> reset() async {
    _ticker?.cancel();
    _ticker = null;
    _countdownDeadline = null;
    _accidentId = null;
    _simulated = false;
    _calledForIncident = false;
    _note = null;
    _frozenRecipients = const <_FrozenRecipient>[];
    _busy = false;
    await locationService.stopTracking();
    _setState(
      const EmergencyUiState.initial().copyWith(
        contacts: localData.contacts.activeOrdered(),
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );
  }

  void setNote(String? note) {
    _note = note;
    _setState(_state.copyWith(note: note));
  }

  /// Prevents removing the last selected contact: an emergency always has at
  /// least one recipient.
  void toggleContact(String id) {
    final activeIds =
        localData.contacts.activeOrdered().map((c) => c.id).toSet();
    if (!activeIds.contains(id)) return;

    if (_selectedContactIds.contains(id)) {
      if (_selectedContactIds.length <= 1) return;
      _selectedContactIds.remove(id);
    } else {
      _selectedContactIds.add(id);
    }
    _setState(
      _state.copyWith(
        contacts: localData.contacts.activeOrdered(),
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );
  }

  void selectAllContacts() {
    _selectedContactIds
      ..clear()
      ..addAll(localData.contacts.activeOrdered().map((c) => c.id));
    _setState(
      _state.copyWith(
        contacts: localData.contacts.activeOrdered(),
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );
  }

  /// Creates the initial alerts for accidents that `RecoveryService` moved to
  /// `alertTriggered` while the app was not running.
  ///
  /// Only queued records are created; real SMS still needs the user, and the
  /// System Test path keeps using the simulated sender.
  /// Idempotent: deterministic alert IDs + repository dedupe prevent duplicates.
  Future<void> recoverPendingAlerts() async {
    if (_disposed || _state.isActive) return;
    List<String> ids;
    try {
      ids = localData.accidents.triggeredWithoutInitialAlerts();
    } catch (e) {
      debugPrint(
          'recoverPendingAlerts: failed to read recovery candidates: $e');
      return;
    }
    if (ids.isEmpty) return;

    final settings = localData.settings.current;
    final builder = _messageBuilder ??
        EmergencyMessageBuilder(languageCode: settings.languageCode);
    for (final id in ids) {
      try {
        final accident = localData.accidents.byId(id);
        if (accident == null) continue;
        // Only recovery-triggered, unresolved accidents may get auto-created alerts.
        if (accident.status != AccidentStatus.alertTriggered) continue;
        final existing = localData.alerts.forAccident(id);
        if (existing.any((a) => a.kind == AlertKind.initial && !a.isDeleted)) {
          await localData.alerts.refreshAlertSummary(id);
          continue;
        }
        final contacts = localData.contacts.activeOrdered();
        if (contacts.isEmpty) {
          debugPrint(
              'recoverPendingAlerts: no contacts for accident $id; leaving for manual handling');
          continue;
        }
        final message = builder.build(
          accident: accident,
          contacts: contacts,
          userName: settings.userDisplayName,
        );
        final created = await localData.alerts.createForAccident(
          accident,
          contacts,
          message,
        );
        // Simulated path only: marks simulated alerts as sentToCarrier in test flow.
        // Real composer-opened alerts are never marked sent here.
        if (accident.detectionSource == DetectionSource.testButton &&
            created.isNotEmpty) {
          await SimulatedAlertSender(localData.alerts).send(created);
        }
        await localData.alerts.refreshAlertSummary(id);
      } catch (e) {
        debugPrint('recoverPendingAlerts: skipped accident $id: $e');
      }
    }
  }

  /// Re-reads contacts after the user edited them on another screen.
  void refreshContacts() {
    final active = localData.contacts.activeOrdered();
    final activeIds = active.map((c) => c.id).toSet();
    _selectedContactIds.removeWhere((id) => !activeIds.contains(id));
    if (_selectedContactIds.isEmpty) _selectedContactIds.addAll(activeIds);
    _setState(
      _state.copyWith(
        contacts: active,
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );
  }

  /// Syncs UI after app lifecycle changes without changing incident state.
  void syncUi() {
    if (_disposed) return;
    final active = localData.contacts.activeOrdered();
    final id = _accidentId;
    final accident = id == null
        ? _state.accident
        : (localData.accidents.byId(id) ?? _state.accident);
    final alerts =
        id == null ? _state.alerts : localData.alerts.forAccident(id);
    final deadline = _countdownDeadline;
    final remaining = deadline == null
        ? _state.remainingSeconds
        : deadline.difference(DateTime.now()).inSeconds.clamp(0, 60);
    _setState(_state.copyWith(
      contacts: active,
      selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      accident: accident,
      alerts: alerts,
      remainingSeconds: _state.phase == EmergencyPhase.countdown
          ? remaining
          : _state.remainingSeconds,
    ));
  }

  /// Hands one alert to the SMS composer and records the outcome.
  /// Returns explicit outcome; "composer opened" is never treated as sent.
  Future<EmergencyActionResult> sendAlertViaSms(EmergencyAlert alert) async {
    return _enqueue(() async {
      EmergencyAlert? latestFor(String alertId) {
        final items = localData.alerts.forAccident(alert.accidentId);
        for (final a in items) {
          if (a.id == alertId) return a;
        }
        return null;
      }

      final current = latestFor(alert.id);
      if (current == null) {
        return const EmergencyActionResult.unavailable(
          message: 'Alert not found.',
        );
      }
      if (current.status == AlertStatus.composerOpened ||
          current.status == AlertStatus.sentToCarrier ||
          current.status == AlertStatus.delivered) {
        return const EmergencyActionResult.alreadyCompleted(
          message: 'Composer already opened for this recipient.',
        );
      }
      if (current.status == AlertStatus.cancelled ||
          current.status == AlertStatus.abandoned) {
        return const EmergencyActionResult.tooLate(
          message: 'This alert can no longer be sent.',
        );
      }

      final claimed = await localData.alerts.claimForSending(alert.id);
      if (!claimed) {
        final latest = latestFor(alert.id);
        if (latest == null) {
          return const EmergencyActionResult.unavailable(
              message: 'Alert not found.');
        }
        if (latest.status == AlertStatus.composerOpened ||
            latest.status == AlertStatus.sentToCarrier ||
            latest.status == AlertStatus.delivered) {
          return const EmergencyActionResult.alreadyCompleted();
        }
        if (latest.status == AlertStatus.cancelled ||
            latest.status == AlertStatus.abandoned) {
          return const EmergencyActionResult.tooLate(
            message: 'This alert can no longer be sent.',
          );
        }
        return const EmergencyActionResult.conflict(
          message: 'Alert is busy or not ready to send.',
        );
      }

      final opened = await smsLauncher.openComposer(
        phone: current.phoneSnapshot,
        body: current.message,
      );
      if (opened) {
        await localData.alerts.markComposerOpened(alert.id);
      } else {
        await localData.alerts.markFailed(
          alert.id,
          code: 'SMS_COMPOSER_NOT_OPENED',
          message: 'Could not open the SMS app.',
        );
      }

      final id = _accidentId;
      if (id != null && id == alert.accidentId) {
        _setState(
          _state.copyWith(alerts: localData.alerts.forAccident(id)),
        );
      }
      return opened
          ? const EmergencyActionResult.completed(
              message: 'SMS composer opened. User confirmation is required.',
            )
          : const EmergencyActionResult.failed(
              message: 'Could not open the SMS app.',
            );
    });
  }

  /// Sends pending alerts one-by-one in priority order. Stops only on user/app
  /// flow constraints, not on a single recipient failure.
  Future<EmergencyActionResult> sendPendingAlertsSequentially() async {
    return _enqueue(() async {
      final id = _accidentId;
      if (id == null) {
        return const EmergencyActionResult.unavailable(
          message: 'No active incident.',
        );
      }
      final pending = localData.alerts
          .forAccident(id)
          .where((a) => a.isPending)
          .toList(growable: false);
      if (pending.isEmpty) {
        return const EmergencyActionResult.alreadyCompleted(
          message: 'No pending alerts.',
        );
      }

      var openedAny = false;
      String? lastFailure;
      for (final alert in pending) {
        final claimed = await localData.alerts.claimForSending(alert.id);
        if (!claimed) continue;
        final opened = await smsLauncher.openComposer(
          phone: alert.phoneSnapshot,
          body: alert.message,
        );
        if (opened) {
          openedAny = true;
          await localData.alerts.markComposerOpened(alert.id);
          // One recipient at a time: return after opening composer.
          _setState(_state.copyWith(alerts: localData.alerts.forAccident(id)));
          return const EmergencyActionResult.completed(
            message:
                'SMS composer opened. Send it, then continue to next recipient.',
          );
        } else {
          lastFailure = 'Could not open SMS composer for a recipient.';
          await localData.alerts.markFailed(
            alert.id,
            code: 'SMS_COMPOSER_NOT_OPENED',
            message: 'Could not open the SMS app.',
          );
        }
      }
      _setState(_state.copyWith(alerts: localData.alerts.forAccident(id)));
      if (openedAny) {
        return const EmergencyActionResult.completed();
      }
      return EmergencyActionResult.failed(
        message: lastFailure ?? 'No pending alert could be opened.',
      );
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _incidentGeneration++;
    _ticker?.cancel();
    _ticker = null;
    _countdownDeadline = null;
    _busy = false;
    try {
      await locationService.dispose();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------

  void _startTicker(int seconds) {
    _ticker?.cancel();
    final total = seconds.clamp(0, 60);
    _countdownDeadline = DateTime.now().add(Duration(seconds: total));
    if (total <= 0) {
      unawaited(_onCountdownExpired());
      return;
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      final deadline = _countdownDeadline;
      if (deadline == null) {
        timer.cancel();
        return;
      }
      final byClock = deadline.difference(DateTime.now()).inSeconds;
      final byTicks = (_state.remainingSeconds - 1).clamp(0, 60);
      // Use wall-clock when it has advanced (real/background case), but also
      // progress under Flutter fake-async tests where DateTime.now() does not move.
      final left =
          byClock < _state.remainingSeconds ? byClock.clamp(0, 60) : byTicks;
      if (left <= 0) {
        timer.cancel();
        _setState(_state.copyWith(
            phase: EmergencyPhase.countdown, remainingSeconds: 0));
        unawaited(_onCountdownExpired());
        return;
      }
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.countdown,
          remainingSeconds: left,
        ),
      );
    });
  }

  Future<EmergencyActionResult> _onCountdownExpired() async {
    return _enqueue(() async {
      if (_disposed) return const EmergencyActionResult.unavailable();
      final id = _accidentId;
      if (id == null) return const EmergencyActionResult.unavailable();
      final accident = localData.accidents.byId(id);
      if (accident == null) {
        return const EmergencyActionResult.unavailable();
      }
      // If user already acted, do nothing.
      if (accident.status == AccidentStatus.cancelled ||
          accident.status == AccidentStatus.resolved ||
          accident.status == AccidentStatus.alertTriggered) {
        final phase = switch (accident.status) {
          AccidentStatus.cancelled => EmergencyPhase.cancelled,
          AccidentStatus.resolved => EmergencyPhase.completed,
          _ => EmergencyPhase.awaitingConfirmation,
        };
        _setState(
          _state.copyWith(
            phase: phase,
            remainingSeconds: 0,
            accident: accident,
            alerts: localData.alerts.forAccident(id),
          ),
        );
        return const EmergencyActionResult.alreadyCompleted();
      }
      if (accident.status != AccidentStatus.detected &&
          accident.status != AccidentStatus.countdown) {
        return const EmergencyActionResult.tooLate();
      }

      final triggered = await localData.accidents.markAlertTriggered(
        id,
        TriggerReason.countdownExpired,
      );
      if (triggered) {
        await _createAndSendAlerts();
        await _autoCallEmergency(id);
      }

      final latest = localData.accidents.byId(id);
      if (latest == null) return const EmergencyActionResult.unavailable();
      final phase = switch (latest.status) {
        AccidentStatus.cancelled => EmergencyPhase.cancelled,
        AccidentStatus.resolved => EmergencyPhase.completed,
        _ => EmergencyPhase.awaitingConfirmation,
      };
      _setState(
        _state.copyWith(
          phase: phase,
          remainingSeconds: 0,
          accident: latest,
          alerts: localData.alerts.forAccident(id),
        ),
      );
      return triggered
          ? const EmergencyActionResult.completed()
          : const EmergencyActionResult.alreadyCompleted();
    });
  }

  Future<void> _createAndSendAlerts() async {
    final id = _accidentId;
    if (id == null) return;
    final accident = localData.accidents.byId(id);
    if (accident == null) return;

    final contacts = _frozenAsContacts();
    if (contacts.isEmpty) {
      _setState(
        _state.copyWith(
          errorMessage: 'No emergency contacts available for this incident.',
          accident: accident,
          alerts: localData.alerts.forAccident(id),
        ),
      );
      return;
    }
    final message = _buildMessage(accident);
    final created = await localData.alerts.createForAccident(
      accident,
      contacts,
      message,
    );
    String? sendNote;
    if (_simulated) {
      await SimulatedAlertSender(localData.alerts).send(created);
    } else {
      sendNote = await _autoSendViaSms(created);
    }
    await localData.alerts.refreshAlertSummary(id);

    _setState(
      _state.copyWith(
        accident: localData.accidents.byId(id) ?? accident,
        message: message,
        alerts: localData.alerts.forAccident(id),
        note: sendNote ?? _state.note,
      ),
    );
  }

  Future<void> _createFollowUp(Accident accident, AlertKind kind) async {
    final builder = _messageBuilder ??
        EmergencyMessageBuilder(
          languageCode: localData.settings.current.languageCode,
        );
    final message = builder.build(
      accident: accident,
      contacts: _frozenAsContacts(),
      note: kind == AlertKind.cancellation
          ? '\u062a\u0645 \u0625\u0644\u063a\u0627\u0621 \u0627\u0644\u0625\u0646\u0630\u0627\u0631 - \u0627\u0644\u0634\u062e\u0635 \u0628\u062e\u064a\u0631 / False alarm - the person is safe.'
          : _note,
    );
    final created = await localData.alerts.createFollowUp(
      accident,
      kind: kind,
      message: message,
    );
    String? sendNote;
    if (_simulated) {
      await SimulatedAlertSender(localData.alerts).send(created);
    } else {
      sendNote = await _autoSendViaSms(created);
    }
    await localData.alerts.refreshAlertSummary(accident.id);
    if (sendNote != null) {
      _setState(_state.copyWith(note: sendNote));
    }
  }

  /// Sends queued alerts in the background with SEND_SMS (no composer).
  ///
  /// This path needs no internet: the platform SMS stack only needs the
  /// cellular radio, and the body carries the coordinates themselves so the
  /// recipient can still find the place when they cannot open the map link.
  ///
  /// Returns a short note for the UI (null when there is nothing to say).
  /// Without the permission nothing is sent and nothing is written: the alerts
  /// stay queued so the SMS buttons on the emergency screen still work.
  Future<String?> _autoSendViaSms(List<EmergencyAlert> alerts) async {
    if (alerts.isEmpty) return null;

    // Give the fix started with the incident a short window first, so the text
    // carries the location and the note set below is the last word the UI sees.
    await _awaitLocationBriefly();

    var permitted = false;
    try {
      permitted = await smsSender.hasPermission();
    } catch (e) {
      debugPrint('[SMS] auto-send: permission check failed: $e');
    }
    if (!permitted) {
      debugPrint(
        '[SMS] auto-send skipped: SEND_SMS not granted, '
        '${alerts.length} alert(s) left queued',
      );
      return 'Automatic SMS is off: allow "Send SMS" for ResQDrive in the '
          'phone settings, then send again. Contacts have not been messaged.';
    }

    final accidentId = alerts.first.accidentId;
    final accident = localData.accidents.byId(accidentId);
    var sent = 0;
    var failed = 0;
    var unknown = 0;
    String? firstCode;
    EmergencyAlert? firstRejected;

    for (final alert in alerts) {
      if (alert.channel != AlertChannel.sms) continue;
      final body = _bodyFor(alert, accident);
      try {
        final claimed = await localData.alerts.claimForSending(alert.id);
        if (!claimed) continue;
        final result = await smsSender.send(
          phone: alert.phoneSnapshot,
          body: body,
        );
        debugPrint(
          '[SMS] auto-send to ${_maskPhone(alert.phoneSnapshot)}: '
          '${result.status.name}${result.code == null ? '' : ' (${result.code})'}',
        );
        if (result.status == SmsSendStatus.sent) {
          await localData.alerts.markSent(alert.id);
          sent++;
        } else if (result.status == SmsSendStatus.noPermission) {
          await localData.alerts.markFailed(
            alert.id,
            code: 'SMS_NO_PERMISSION',
            message: 'SMS permission was revoked. Use the SMS app button.',
          );
          firstCode ??= 'NO_PERMISSION';
          failed++;
        } else {
          await localData.alerts.markFailed(
            alert.id,
            code: 'SMS_AUTO_SEND_${result.code ?? 'FAILED'}',
            message: 'Automatic SMS failed. Use the SMS app button.',
          );
          firstCode ??= result.code ?? 'FAILED';
          if (result.code == 'TIMEOUT') {
            // No answer from the radio is not a rejection: the message may
            // still be on its way, so no composer is forced on the user.
            unknown++;
          } else {
            firstRejected ??= alert;
            failed++;
          }
        }
      } catch (e) {
        debugPrint(
          '[SMS] auto-send exception for ${_maskPhone(alert.phoneSnapshot)}: $e',
        );
        try {
          await localData.alerts.markFailed(
            alert.id,
            code: 'SMS_AUTO_SEND_EXCEPTION',
            message: e.toString(),
          );
        } catch (_) {}
        firstCode ??= 'EXCEPTION';
        failed++;
      }
    }

    // Only a rejected hand-over falls back to the SMS app, and only once, for
    // the first recipient: an emergency is no time to open three composers.
    if (sent == 0 && firstRejected != null) {
      final opened = await smsLauncher.openComposer(
        phone: firstRejected.phoneSnapshot,
        body: _bodyFor(firstRejected, accident),
      );
      debugPrint('[SMS] composer fallback: ${opened ? 'opened' : 'failed'}');
      if (opened) {
        await localData.alerts.markComposerOpened(firstRejected.id);
      }
    }

    if (sent > 0 && failed + unknown == 0) {
      return 'Automatic SMS handed to the carrier for $sent contact(s).';
    }
    if (sent > 0) {
      return 'Automatic SMS went out to $sent contact(s); '
          '${failed + unknown} failed (${firstCode ?? 'error'}). '
          'Use the SMS buttons for the rest.';
    }
    return 'Automatic SMS failed (${firstCode ?? 'unknown error'}). '
        'Use the SMS buttons on this screen to send it by hand.';
  }

  /// The text that should leave the phone right now. The first alert of an
  /// incident is rebuilt from the accident record so it carries the freshest
  /// location; follow-ups keep the text frozen when they were created.
  String _bodyFor(EmergencyAlert alert, Accident? accident) {
    if (alert.kind != AlertKind.initial || accident == null) {
      return alert.message;
    }
    return _buildMessage(accident);
  }

  static String _maskPhone(String phone) =>
      phone.length <= 4 ? phone : '***${phone.substring(phone.length - 4)}';

  void _startLocationCapture(String accidentId) {
    final future = _captureLocation(accidentId);
    _locationCapture = future;
    unawaited(future);
  }

  /// Waits a few seconds at most for the capture started with the incident.
  /// A missing fix never blocks the alert.
  Future<void> _awaitLocationBriefly([
    Duration limit = const Duration(seconds: 3),
  ]) async {
    final pending = _locationCapture;
    if (pending == null) return;
    try {
      await pending.timeout(limit);
    } on TimeoutException {
      debugPrint('[SMS] no location yet after ${limit.inSeconds}s; sending now');
    } catch (e) {
      debugPrint('[SMS] location capture failed: $e');
    }
  }

  /// Sends one real SMS to the first selected contact.
  ///
  /// This is how the owner proves on a real phone, with mobile data and Wi-Fi
  /// off, that the automatic path works, without having to crash a car.
  Future<EmergencyActionResult> sendTestSms() {
    return _enqueue(() async {
      final contacts = _selectedContacts();
      if (contacts.isEmpty) {
        return const EmergencyActionResult.unavailable(
          message: 'Add at least one emergency contact first.',
        );
      }
      final contact = contacts.first;
      final phone = PhoneNormalizer.normalize(contact.phoneE164) ??
          PhoneNormalizer.normalize(contact.phoneDisplay);
      if (phone == null) {
        return EmergencyActionResult.failed(
          message: '${contact.name} has no usable phone number.',
        );
      }
      var permitted = false;
      try {
        permitted = await smsSender.hasPermission();
      } catch (e) {
        debugPrint('[SMS] test send: permission check failed: $e');
      }
      if (!permitted) {
        debugPrint('[SMS] test send blocked: SEND_SMS not granted');
        return const EmergencyActionResult.failed(
          message: 'SMS permission is not granted. Allow "Send SMS" for '
              'ResQDrive in the phone settings, then try again.',
        );
      }

      String locationLine = 'Location: unavailable.';
      try {
        final fix = await locationService.getCurrentLocation(
          timeout: const Duration(seconds: 6),
          allowLastKnownFallback: true,
        );
        final loc = fix.location;
        if (loc != null) {
          final coords =
              '${loc.latitude.toStringAsFixed(6)}, ${loc.longitude.toStringAsFixed(6)}';
          locationLine = 'Location: $coords';
        }
      } catch (e) {
        debugPrint('[SMS] test send: location failed: $e');
      }

      final body = 'ResQDrive test SMS from this phone. '
          'Automatic emergency SMS works with no internet. $locationLine';
      final result = await smsSender.send(phone: phone, body: body);
      debugPrint(
        '[SMS] test send to ${_maskPhone(phone)}: '
        '${result.status.name}${result.code == null ? '' : ' (${result.code})'}',
      );
      if (result.status == SmsSendStatus.sent) {
        return EmergencyActionResult.completed(
          message: 'Test SMS handed to the carrier for ${contact.name}. '
              'Check that phone now; mobile data can stay off.',
        );
      }
      return EmergencyActionResult.failed(
        message: 'Test SMS failed (${result.code ?? result.status.name}). '
            'Check that SEND_SMS is allowed for ResQDrive and that the SIM '
            'can send SMS.',
      );
    });
  }

  /// Emergency number dialed when the countdown expires (Egypt ambulance).
  static const String emergencyNumber = '123';

  /// Places the emergency call once per incident, after the countdown expired.
  ///
  /// It runs after the SMS on purpose: a missing CALL_PHONE permission, a
  /// disabled switch or a failed dial never stops the alerts from going out.
  Future<void> _autoCallEmergency(String accidentId) async {
    if (_simulated) {
      debugPrint('[CALL] skipped: simulated incident');
      return;
    }
    if (_calledForIncident) {
      debugPrint('[CALL] skipped: already dialed for this incident');
      return;
    }
    if (!localData.settings.current.autoCallEmergency) {
      debugPrint('[CALL] skipped: automatic emergency call is off in settings');
      return;
    }

    var permitted = false;
    try {
      permitted = await phoneCaller.hasPermission();
    } catch (e) {
      debugPrint('[CALL] permission check failed: $e');
    }
    if (!permitted) {
      debugPrint('[CALL] skipped: CALL_PHONE not granted, SMS only');
      _appendNote('Emergency call not placed: allow "Phone" for ResQDrive.');
      return;
    }

    _calledForIncident = true;
    try {
      final result = await phoneCaller.call(number: emergencyNumber);
      debugPrint(
        '[CALL] $emergencyNumber for $accidentId: ${result.status.name}'
        '${result.code == null ? '' : ' (${result.code})'}',
      );
      if (!result.isPlaced) {
        _appendNote(
          'Emergency call failed (${result.code ?? 'unknown error'}).',
        );
      }
    } catch (e) {
      debugPrint('[CALL] exception: $e');
      _appendNote('Emergency call failed (exception).');
    }
  }

  void _appendNote(String extra) {
    final current = _state.note;
    final note = current == null || current.isEmpty ? extra : '$current $extra';
    _setState(_state.copyWith(note: note));
  }

  Future<void> _captureLocation(String accidentId) async {
    final generation = _incidentGeneration;
    try {
      final timeoutSec =
          localData.settings.current.gpsFreshFixTimeoutSec.clamp(3, 15);
      final result = await locationService.getCurrentLocation(
        timeout: Duration(seconds: timeoutSec),
        allowLastKnownFallback: true,
      );
      if (_disposed ||
          generation != _incidentGeneration ||
          _accidentId != accidentId) {
        return;
      }
      final location = result.location;
      GpsFix? fix;
      if (location != null &&
          isValidLocation(
            location,
            maxAge: location.source == LocationCaptureStatus.fresh
                ? maxFreshLocationAge
                : maxLastKnownLocationAge,
          )) {
        final isFresh = location.source == LocationCaptureStatus.fresh &&
            (location.age ?? Duration.zero) <= maxFreshLocationAge;
        fix = GpsFix(
          lat: location.latitude,
          lng: location.longitude,
          accuracyM: location.accuracy ?? 0,
          timestampMs: location.timestamp.millisecondsSinceEpoch,
          speedMps: location.speedMps,
          source: isFresh ? LocationSource.fresh : LocationSource.lastKnown,
        );
      }

      if (fix != null) {
        await localData.accidents.updateLocation(accidentId, fix);
      }
      if (_disposed ||
          generation != _incidentGeneration ||
          _accidentId != accidentId) {
        return;
      }
      final accident = localData.accidents.byId(accidentId);
      if (accident == null) return;
      final locationNote = switch (result.status) {
        LocationResultStatus.permissionDenied =>
          'Location permission denied; using available location only if valid.',
        LocationResultStatus.permissionPermanentlyDenied =>
          'Location permission permanently denied; enable it in system settings.',
        LocationResultStatus.serviceDisabled =>
          'Location services are disabled.',
        LocationResultStatus.unavailable =>
          result.message ?? 'Location unavailable.',
        LocationResultStatus.error => 'Location unavailable due to an error.',
        LocationResultStatus.success => result.message,
      };
      _setState(
        _state.copyWith(
          accident: accident,
          message: _buildMessage(accident),
          usingLastKnownLocation: fix?.source == LocationSource.lastKnown,
          note: _note ?? (fix == null ? locationNote : null),
        ),
      );
    } catch (e) {
      debugPrint('EmergencyController._captureLocation failed: $e');
      if (_disposed ||
          generation != _incidentGeneration ||
          _accidentId != accidentId) {
        return;
      }
      _setState(
        _state.copyWith(
          note: _note ?? 'Location could not be confirmed for this incident.',
        ),
      );
    }
  }

  List<EmergencyContact> _selectedContacts() {
    final active = localData.contacts.activeOrdered();
    if (_selectedContactIds.isEmpty) return active;
    final selected =
        active.where((c) => _selectedContactIds.contains(c.id)).toList();
    return selected.isEmpty ? active : selected;
  }

  List<_FrozenRecipient> _freezeRecipients() {
    final contacts = _selectedContacts();
    final seen = <String>{};
    final frozen = <_FrozenRecipient>[];
    for (final c in contacts) {
      final canonical = PhoneNormalizer.normalize(c.phoneE164) ??
          PhoneNormalizer.normalize(c.phoneDisplay);
      if (canonical == null || !seen.add(canonical)) continue;
      frozen.add(
        _FrozenRecipient(
          contactId: c.id,
          name: c.name.trim(),
          phoneE164: canonical,
          languageCode: localData.settings.current.languageCode,
        ),
      );
    }
    return frozen;
  }

  List<EmergencyContact> _frozenAsContacts() {
    return _frozenRecipients
        .map(
          (r) => EmergencyContact(
            id: r.contactId,
            name: r.name,
            phoneE164: r.phoneE164,
            phoneDisplay: r.phoneE164,
            priority: 1,
            isActive: true,
          ),
        )
        .toList(growable: false);
  }

  String _buildMessage(Accident accident) {
    final builder = _messageBuilder ??
        EmergencyMessageBuilder(
          languageCode: localData.settings.current.languageCode,
        );
    return builder.build(
      accident: accident,
      contacts: _selectedContacts(),
      note: _note,
      callbackNumber: null, // no verified callback number field in settings yet
      userName: localData.settings.current.userDisplayName,
    );
  }

  int _remainingFrom(Accident accident, int fallback) {
    final total = accident.countdownSec ?? fallback;
    final startedAt = accident.countdownStartedAt;
    if (startedAt == null) return total;
    final elapsed = (DateTime.now().millisecondsSinceEpoch - startedAt) ~/ 1000;
    return (total - elapsed).clamp(0, total);
  }

  void _setState(EmergencyUiState next) {
    if (_disposed) return;
    _state = next;
    onStateChanged?.call(_state);
  }

  void _fail(Object error) {
    _setState(
      _state.copyWith(
        phase: EmergencyPhase.error,
        errorMessage: error.toString(),
        remainingSeconds: 0,
      ),
    );
  }

  String? _nativeEventDedupeKey(Map<String, dynamic> event) {
    final explicit = event['eventId'] ?? event['id'] ?? event['event_id'];
    if (explicit != null && explicit.toString().trim().isNotEmpty) {
      return 'id:${explicit.toString().trim()}';
    }
    final timestamp = _num(event['timestamp'])?.toInt();
    if (timestamp == null) return null;
    final source = (event['source'] ?? '').toString();
    final lat = _num(event['lat'])?.toStringAsFixed(5) ?? '';
    final lng =
        (_num(event['lon']) ?? _num(event['lng']))?.toStringAsFixed(5) ?? '';
    return 'ts:$timestamp|src:$source|$lat,$lng';
  }

  static double? _num(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static bool _validCoordinates(double lat, double lng) =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;
}
