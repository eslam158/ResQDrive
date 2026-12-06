import 'dart:async';

import '../data/data.dart';
import '../features/system_test/simulated_alert_sender.dart';
import '../services/native_bridge.dart';
import 'emergency_message_builder.dart';
import 'location_model.dart';
import 'location_service.dart';
import 'sms_launcher.dart';

const Object _notSet = Object();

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
      message:
          identical(message, _notSet) ? this.message : message as String?,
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
    NativeBridge? nativeBridge,
    EmergencyMessageBuilder? messageBuilder,
    this.onStateChanged,
  })  : locationService = locationService ?? LocationService(),
        smsLauncher = smsLauncher ?? const UrlLauncherSmsLauncher(),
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
  final NativeBridge nativeBridge;
  final EmergencyMessageBuilder? _messageBuilder;
  final void Function(EmergencyUiState state)? onStateChanged;

  EmergencyUiState _state = const EmergencyUiState.initial();
  Timer? _ticker;
  String? _accidentId;
  bool _simulated = false;
  bool _busy = false;
  String? _note;
  int _remaining = 0;
  final Set<String> _selectedContactIds = <String>{};
  final Set<String> _seenNativeEvents = <String>{};

  EmergencyUiState get state => _state;

  List<EmergencyAlert> get pendingAlerts =>
      _state.alerts.where((alert) => alert.isPending).toList(growable: false);

  /// Starts the Phase 10 System Test. Records a real accident with
  /// `detectionSource = testButton` and sends only simulated alerts.
  Future<bool> startTest() {
    return _start(
      const DetectionResult(
        eventClass: EventClass.crash,
        confidence: 1.0,
        severity: Severity.severe,
        detectionSource: DetectionSource.testButton,
      ),
      captureLocation: false,
      simulated: true,
    );
  }

  /// Called for every `crash` event coming from the Kotlin monitoring service.
  Future<bool> startFromNative(Map<String, dynamic> event) async {
    final timestamp = _num(event['timestamp'])?.toInt();
    if (timestamp != null) {
      final key = '$timestamp:${event['source'] ?? ''}';
      if (!_seenNativeEvents.add(key)) return false;
    }
    if (_state.isActive) return false;

    final confidence =
        (_num(event['crashProbability']) ?? _num(event['confidence']) ?? 0.9)
            .clamp(0.0, 1.0)
            .toDouble();
    final lat = _num(event['lat']);
    final lng = _num(event['lon']) ?? _num(event['lng']);
    final accuracy = _num(event['accuracyM']) ?? _num(event['accuracy']);
    final speedKmh = _num(event['speedKmh']);
    final detectionSource =
        event['source'] == 'model' ? DetectionSource.aiCnn : DetectionSource.unknown;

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

    return _start(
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
    );
  }

  Future<bool> _start(
    DetectionResult result, {
    GpsFix? fix,
    required bool captureLocation,
    required bool simulated,
  }) async {
    if (_state.isActive || _busy) return false;
    _busy = true;

    _selectedContactIds.removeWhere(
      (id) => localData.contacts.byId(id) == null,
    );
    if (_selectedContactIds.isEmpty) {
      _selectedContactIds
          .addAll(localData.contacts.activeOrdered().map((c) => c.id));
    }

    _setState(
      EmergencyUiState(
        phase: EmergencyPhase.preparing,
        note: _note,
        contacts: localData.contacts.activeOrdered(),
        selectedContactIds: Set<String>.unmodifiable(_selectedContactIds),
      ),
    );

    try {
      final recorded = await localData.accidents.recordDetected(
        result,
        fix: fix,
      );
      _accidentId = recorded.id;
      _simulated = simulated || result.detectionSource == DetectionSource.testButton;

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
          if (captureLocation) unawaited(_captureLocation(recorded.id));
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
          if (captureLocation) unawaited(_captureLocation(current.id));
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
      if (captureLocation) unawaited(_captureLocation(recorded.id));
      return true;
    } catch (error) {
      _fail(error);
      return false;
    } finally {
      _busy = false;
    }
  }

  /// The user pressed "Confirm Help": stop waiting and trigger immediately.
  Future<void> confirmHelp() async {
    final id = _accidentId;
    if (id == null || _busy) return;
    if (!_state.canConfirmHelp) return;
    _busy = true;
    _ticker?.cancel();
    _ticker = null;

    try {
      final triggered = await localData.accidents.markAlertTriggered(
        id,
        TriggerReason.manualSos,
      );
      if (triggered) await _createAndSendAlerts();
      final latest = localData.accidents.byId(id);
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.helpConfirmed,
          remainingSeconds: 0,
          accident: latest,
          alerts: localData.alerts.forAccident(id),
        ),
      );
    } catch (error) {
      _fail(error);
    } finally {
      _busy = false;
    }
  }

  /// "I am OK" before/after alerts were queued.
  Future<void> cancel() async {
    if (_busy) return;
    _busy = true;
    _ticker?.cancel();
    _ticker = null;

    try {
      await nativeBridge.stopAlarm();
      final id = _accidentId;
      if (id != null) {
        final accident = localData.accidents.byId(id);
        if (accident != null) {
          if (accident.status == AccidentStatus.detected ||
              accident.status == AccidentStatus.countdown) {
            await localData.accidents.cancel(id);
            await localData.alerts.cancelPendingFor(id);
          } else if (accident.status == AccidentStatus.alertTriggered) {
            await localData.alerts.cancelPendingFor(id);
            await localData.accidents.markResolved(id);
            if (localData.settings.current.sendCancellationUpdate) {
              await _createFollowUp(accident, AlertKind.cancellation);
            }
          }
        }
      }
      final latest = id == null ? null : localData.accidents.byId(id);
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.cancelled,
          remainingSeconds: 0,
          accident: latest,
          alerts: id == null
              ? const <EmergencyAlert>[]
              : localData.alerts.forAccident(id),
        ),
      );
      _accidentId = null;
    } catch (error) {
      _fail(error);
    } finally {
      _busy = false;
    }
  }

  /// The user is safe after alerts went out: resolve and (optionally) tell the
  /// contacts that it was a false alarm.
  Future<void> complete() async {
    final id = _accidentId;
    if (id == null || _busy) return;
    _busy = true;
    _ticker?.cancel();
    _ticker = null;

    try {
      final accident = localData.accidents.byId(id);
      if (accident != null) {
        await localData.alerts.cancelPendingFor(id);
        await localData.accidents.markResolved(id);
        if (accident.status == AccidentStatus.alertTriggered &&
            localData.settings.current.sendCancellationUpdate) {
          await _createFollowUp(accident, AlertKind.cancellation);
        }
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
    } catch (error) {
      _fail(error);
    } finally {
      _busy = false;
    }
  }

  Future<void> reset() async {
    _ticker?.cancel();
    _ticker = null;
    _accidentId = null;
    _simulated = false;
    _note = null;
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
  Future<void> recoverPendingAlerts() async {
    if (_state.isActive) return;
    final ids = localData.accidents.triggeredWithoutInitialAlerts();
    if (ids.isEmpty) return;

    final settings = localData.settings.current;
    final builder = _messageBuilder ??
        EmergencyMessageBuilder(languageCode: settings.languageCode);
    for (final id in ids) {
      final accident = localData.accidents.byId(id);
      if (accident == null) continue;
      final contacts = localData.contacts.activeOrdered();
      final message = builder.build(accident: accident, contacts: contacts);
      final created = await localData.alerts.createForAccident(
        accident,
        contacts,
        message,
      );
      if (accident.detectionSource == DetectionSource.testButton) {
        await SimulatedAlertSender(localData.alerts).send(created);
      }
      await localData.alerts.refreshAlertSummary(id);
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

  /// Hands one alert to the SMS composer and records the outcome.
  Future<bool> sendAlertViaSms(EmergencyAlert alert) async {
    final claimed = await localData.alerts.claimForSending(alert.id);
    if (!claimed) return false;

    final opened = await smsLauncher.openComposer(
      phone: alert.phoneSnapshot,
      body: alert.message,
    );
    if (opened) {
      await localData.alerts.markSent(alert.id);
    } else {
      await localData.alerts.markFailed(
        alert.id,
        code: 'SMS_COMPOSER_NOT_OPENED',
        message: 'Could not open the SMS app.',
      );
    }

    final id = _accidentId;
    if (id != null) {
      _setState(
        _state.copyWith(alerts: localData.alerts.forAccident(id)),
      );
    }
    return opened;
  }

  Future<void> dispose() async {
    _ticker?.cancel();
    _ticker = null;
    await locationService.dispose();
  }

  // ---------------------------------------------------------------------------

  void _startTicker(int seconds) {
    _ticker?.cancel();
    _remaining = seconds.clamp(0, 60);
    if (_remaining <= 0) {
      unawaited(_onCountdownExpired());
      return;
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick >= _remaining) {
        timer.cancel();
        unawaited(_onCountdownExpired());
        return;
      }
      final left = _remaining - timer.tick;
      _setState(
        _state.copyWith(
          phase: EmergencyPhase.countdown,
          remainingSeconds: left,
        ),
      );
    });
  }

  Future<void> _onCountdownExpired() async {
    // A manual "Confirm Help"/"I am OK" already took over the transition.
    if (_busy) return;
    final id = _accidentId;
    if (id == null) return;
    _ticker?.cancel();
    _ticker = null;

    final triggered = await localData.accidents.markAlertTriggered(
      id,
      TriggerReason.countdownExpired,
    );
    if (triggered) await _createAndSendAlerts();

    final latest = localData.accidents.byId(id);
    if (latest == null) return;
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
  }

  Future<void> _createAndSendAlerts() async {
    final id = _accidentId;
    if (id == null) return;
    final accident = localData.accidents.byId(id);
    if (accident == null) return;

    final contacts = _selectedContacts();
    final message = _buildMessage(accident);
    final created = await localData.alerts.createForAccident(
      accident,
      contacts,
      message,
    );
    if (_simulated) {
      await SimulatedAlertSender(localData.alerts).send(created);
    }
    await localData.alerts.refreshAlertSummary(id);

    _setState(
      _state.copyWith(
        accident: localData.accidents.byId(id) ?? accident,
        message: message,
        alerts: localData.alerts.forAccident(id),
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
      contacts: _selectedContacts(),
      note: kind == AlertKind.cancellation
          ? 'تم إلغاء الإنذار — الشخص بخير / False alarm — the person is safe.'
          : _note,
    );
    final created = await localData.alerts.createFollowUp(
      accident,
      kind: kind,
      message: message,
    );
    if (_simulated) {
      await SimulatedAlertSender(localData.alerts).send(created);
    }
    await localData.alerts.refreshAlertSummary(accident.id);
  }

  Future<void> _captureLocation(String accidentId) async {
    try {
      final result = await locationService.getCurrentLocation();
      final location = result.location;
      GpsFix? fix;
      if (location != null && isValidLocation(location)) {
        fix = GpsFix(
          lat: location.latitude,
          lng: location.longitude,
          accuracyM: location.accuracy ?? 0,
          timestampMs: location.timestamp.millisecondsSinceEpoch,
          speedMps: location.speedMps,
          source: LocationSource.fresh,
        );
      } else {
        final last = locationService.latestLocation;
        if (last != null && isValidLocation(last)) {
          fix = GpsFix(
            lat: last.latitude,
            lng: last.longitude,
            accuracyM: last.accuracy ?? 0,
            timestampMs: last.timestamp.millisecondsSinceEpoch,
            speedMps: last.speedMps,
            source: LocationSource.lastKnown,
          );
        }
      }
      if (fix == null) return;

      await localData.accidents.updateLocation(accidentId, fix);
      if (_accidentId != accidentId) return;
      final accident = localData.accidents.byId(accidentId);
      if (accident == null) return;
      _setState(
        _state.copyWith(
          accident: accident,
          message: _buildMessage(accident),
          usingLastKnownLocation: fix.source == LocationSource.lastKnown,
        ),
      );
    } catch (_) {
      // GPS is best effort on the emergency path.
    }
  }

  List<EmergencyContact> _selectedContacts() {
    final active = localData.contacts.activeOrdered();
    if (_selectedContactIds.isEmpty) return active;
    final selected =
        active.where((c) => _selectedContactIds.contains(c.id)).toList();
    return selected.isEmpty ? active : selected;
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
    );
  }

  int _remainingFrom(Accident accident, int fallback) {
    final total = accident.countdownSec ?? fallback;
    final startedAt = accident.countdownStartedAt;
    if (startedAt == null) return total;
    final elapsed =
        (DateTime.now().millisecondsSinceEpoch - startedAt) ~/ 1000;
    return (total - elapsed).clamp(0, total);
  }

  void _setState(EmergencyUiState next) {
    _state = next;
    onStateChanged?.call(_state);
  }

  void _fail(Object error) {
    _setState(
      _state.copyWith(
        phase: EmergencyPhase.error,
        errorMessage: error.toString(),
      ),
    );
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
