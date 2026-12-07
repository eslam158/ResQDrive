import 'dart:async';
import 'package:flutter/material.dart';

import 'data/data.dart';
import 'features/auth/account_screen.dart';
import 'features/auth/auth_gate.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/supabase_auth_backend.dart';
import 'features/contacts/emergency_contacts_screen.dart';
import 'features/settings/alert_settings_section.dart';
import 'features/sync/connectivity_provider.dart';
import 'features/sync/supabase_remote.dart';
import 'features/sync/sync_service.dart';
import 'emergency/emergency_controller.dart';
import 'emergency/emergency_message_builder.dart';
import 'emergency/emergency_call_launcher.dart';
import 'services/native_bridge.dart';

part 'screens/home_screen.dart';
part 'screens/monitoring_screen.dart';
part 'screens/accident_alert_screen.dart';
part 'screens/emergency_screen.dart';
part 'screens/history_screen.dart';
part 'screens/settings_screen.dart';
part 'widgets/reusable_widgets.dart';

/// Local date/time used by History and the simulated alert message.
String _formatDateTime(int ms) {
  final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Local data first: the emergency path must be ready even if auth fails.
  final localData = await LocalData.open(openDeferred: false);

  // Supabase only restores the locally stored session here; it does not block
  // on the network and returns an unavailable backend instead of crashing.
  final backend = await SupabaseAuthBackend.initialize();

  // `late` lets auth and sync reference each other: auth needs a final-push
  // hook, and sync needs to know whether a session exists.
  late final AuthRepository auth;
  late final SyncService sync;

  auth = AuthRepository(
    backend: backend,
    localData: localData,
    onMonitoringStop: () async {
      // PHASE 7 / NATIVE HOOK: request the monitoring service to stop here.
      // Removing MainScreen also stops its timers.
    },
    finalPush: () async {
      // Best effort: a failure or offline state never blocks sign-out.
      await sync.syncNow();
    },
  );

  final remote = await SupabaseRemote.tryCreate();
  sync = SyncService(
    localData: localData,
    remote: remote,
    isSignedIn: () => auth.currentUser != null,
    currentUserId: () => auth.currentUser?.id,
    connectivity: ConnectivityProvider.watch(),
  );

  // Every persisted user-data write asks for a debounced background sync
  // (settings/contacts/accidents/alerts/trips). The service itself defers
  // while an accident is in countdown or alerts are pending.
  localData.onLocalWrite = () => sync.requestSync();

  // Login / app-start trigger. A phone that has never completed a full restore
  // pulls everything first; afterwards normal incremental sync runs.
  auth.authChanges().listen((user) {
    if (user == null) return;
    _triggerCloudWork(localData, auth, sync);
  });

  runApp(RiskDriveApp(localData: localData, auth: auth, sync: sync));
}

/// Starts a restore on a phone that has never completed one, otherwise a
/// normal sync. No-op until a session exists and the history boxes are open.
void _triggerCloudWork(
  LocalData local,
  AuthRepository auth,
  SyncService sync,
) {
  if (auth.currentUser == null || !local.historyReady) return;
  if (local.lastFullRestoreAt == null) {
    unawaited(sync.restoreFromCloud());
  } else {
    sync.requestSync(debounce: false);
  }
}

class RiskDriveApp extends StatefulWidget {
  /// [localData]/[auth] are optional only so the existing widget smoke test can
  /// build the original demo UI. `main()` always supplies both.
  const RiskDriveApp({super.key, this.localData, this.auth, this.sync});

  final LocalData? localData;
  final AuthRepository? auth;
  final SyncService? sync;

  @override
  State<RiskDriveApp> createState() => _RiskDriveAppState();
}

class _RiskDriveAppState extends State<RiskDriveApp> {
  bool isDark = true;
  bool isArabic = true;

  static const Color green = Color(0xFF16A36A);

  @override
  void initState() {
    super.initState();
    // Restore the persisted appearance/language before the first frame.
    final settings = widget.localData?.settings.current;
    if (settings != null) {
      isDark = settings.isDarkMode;
      isArabic = settings.languageCode == 'ar';
    }

    // Trips/log/history open after the first frame (docs/01 §13). Sync waits
    // for them so a pull can never advance the trips cursor into a closed box.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_openHistoryThenSync());
    });
  }

  /// Persists the theme choice through the settings repository.
  void _changeTheme(bool value) {
    setState(() => isDark = value);
    final settings = widget.localData?.settings;
    if (settings == null) return;
    unawaited(
      settings.update((current) => current.copyWith(isDarkMode: value)),
    );
  }

  /// Persists the language choice through the settings repository.
  void _changeLanguage(bool value) {
    setState(() => isArabic = value);
    final settings = widget.localData?.settings;
    if (settings == null) return;
    unawaited(
      settings.update(
        (current) => current.copyWith(languageCode: value ? 'ar' : 'en'),
      ),
    );
  }

  Future<void> _openHistoryThenSync() async {
    final local = widget.localData;
    if (local == null) return;
    try {
      await local.openDeferredBoxes();
    } catch (_) {
      // History is optional for starting; the emergency path keeps working.
      return;
    }

    final auth = widget.auth;
    final sync = widget.sync;
    if (auth == null || sync == null) return;
    _triggerCloudWork(local, auth, sync);
  }

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF101827) : const Color(0xFFF5F7FA);
    final card = isDark ? const Color(0xFF1D2939) : Colors.white;
    final text = isDark ? const Color(0xFFF5F7FA) : const Color(0xFF101827);
    final muted = isDark ? const Color(0xFF98A2B3) : const Color(0xFF667085);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Risk Drive',
      theme: ThemeData(
        brightness: isDark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: bg,
        primaryColor: green,
        cardColor: card,
        colorScheme: ColorScheme.fromSeed(
          seedColor: green,
          brightness: isDark ? Brightness.dark : Brightness.light,
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: bg,
          foregroundColor: text,
          elevation: 0,
        ),
        bottomNavigationBarTheme: BottomNavigationBarThemeData(
          backgroundColor: card,
          selectedItemColor: green,
          unselectedItemColor: muted,
          type: BottomNavigationBarType.fixed,
        ),
      ),
      home: widget.auth == null
          ? MainScreen(
              isDark: isDark,
              isArabic: isArabic,
              onThemeChanged: _changeTheme,
              onLanguageChanged: _changeLanguage,
            )
          : AuthGate(
              auth: widget.auth!,
              localData: widget.localData!,
              isDark: isDark,
              isArabic: isArabic,
              authenticatedBuilder: (_, __) => MainScreen(
                isDark: isDark,
                isArabic: isArabic,
                auth: widget.auth,
                localData: widget.localData,
                sync: widget.sync,
                onThemeChanged: _changeTheme,
                onLanguageChanged: _changeLanguage,
              ),
            ),
    );
  }
}

class MainScreen extends StatefulWidget {
  final bool isDark;
  final bool isArabic;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<bool> onLanguageChanged;
  final AuthRepository? auth;
  final LocalData? localData;
  final SyncService? sync;

  const MainScreen({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.onThemeChanged,
    required this.onLanguageChanged,
    this.auth,
    this.localData,
    this.sync,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  /// Desktop testing disables the ~25 km/h speed gate. Build with
  /// `--dart-define=RESQ_SPEED_GATE=true` for real driving.
  static const bool useSpeedGate =
      bool.fromEnvironment('RESQ_SPEED_GATE', defaultValue: false);

  // Navigation
  int selectedIndex = 0;

  // Monitoring
  bool isMonitoring = false;

  // Accident Alert
  bool showAlert = false;
  int alertSeconds = 5;
  Timer? _demoTimer;

  // Unified emergency layer (database + native crash events).
  EmergencyController? _emergency;
  EmergencyUiState _emergencyState = const EmergencyUiState.initial();
  StreamSubscription<Map<String, dynamic>>? _nativeEvents;
  bool _emergencyActionBusy = false;

  // Last values pushed by the Kotlin monitoring service.
  Map<String, dynamic> _nativeStatus = const <String, dynamic>{};
  double? speedKmh;
  int? _lastSpeedAtMs;
  double? lastLat;
  double? lastLng;
  String? lastPredictionLabel;

  bool get isSimulatedTest => _emergencyState.isSimulated;

  EmergencyUiState get emergencyState => _emergencyState;

  double get currentSpeedKmh {
    final value = speedKmh;
    if (value == null) return 0;
    final at = _lastSpeedAtMs;
    if (at != null && DateTime.now().millisecondsSinceEpoch - at > 10000) {
      return 0;
    }
    return value;
  }

  bool get hasGpsFix =>
      lastLat != null && lastLng != null && _lastSpeedAtMs != null;

  /// Product countdown from persisted settings (clamped to 5–30 s).
  int get countdownSeconds =>
      widget.localData?.settings.current.safeCountdownSec ??
      AppSettings().safeCountdownSec;

  // App Colors
  static const green = Color(0xFF16A36A);
  static const red = Color(0xFFF04438);
  static const orange = Color(0xFFF79009);

  // Translation
  String tr(String ar, String en) {
    return widget.isArabic ? ar : en;
  }

  // Theme Colors
  Color get bgColor =>
      widget.isDark ? const Color(0xFF101827) : const Color(0xFFF5F7FA);

  Color get cardColor => widget.isDark ? const Color(0xFF1D2939) : Colors.white;

  Color get textColor =>
      widget.isDark ? const Color(0xFFF5F7FA) : const Color(0xFF101827);

  Color get mutedColor =>
      widget.isDark ? const Color(0xFF98A2B3) : const Color(0xFF667085);

  @override
  void initState() {
    super.initState();
    alertSeconds = countdownSeconds;
    final local = widget.localData;
    if (local != null) {
      final controller = EmergencyController(
        localData: local,
        onStateChanged: _onEmergencyState,
      );
      _emergency = controller;
      _emergencyState = controller.state;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_recoverPendingAlerts());
      });
    }
  }

  /// After the first frame, make sure accidents that recovery moved to
  /// `alertTriggered` while the app was closed still get initial alerts.
  Future<void> _recoverPendingAlerts() async {
    final local = widget.localData;
    final controller = _emergency;
    if (local == null || controller == null) return;
    try {
      await local.openDeferredBoxes();
      await local.runStartupTasks(); // idempotent; ensures outbox/recovery ran
      await controller.recoverPendingAlerts();
    } catch (e) {
      debugPrint('Startup emergency recovery failed: $e');
      if (mounted) {
        _showTestError(
          tr(
            'تعذر استعادة حالة الطوارئ بالكامل. تحقق من الحوادث والتنبيهات.',
            'Could not fully restore emergency state. Check incidents/alerts.',
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _demoTimer?.cancel();
    _nativeEvents?.cancel();
    unawaited(_emergency?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _emergency?.syncUi();
      if (mounted) setState(() {});
    }
  }

  void _onEmergencyState(EmergencyUiState state) {
    if (!mounted) {
      _emergencyState = state;
      return;
    }

    setState(() {
      _emergencyState = state;
      alertSeconds = state.remainingSeconds;
      switch (state.phase) {
        case EmergencyPhase.preparing:
        case EmergencyPhase.countdown:
          showAlert = true;
          break;
        case EmergencyPhase.awaitingConfirmation:
        case EmergencyPhase.helpConfirmed:
          showAlert = false;
          selectedIndex = 4;
          break;
        case EmergencyPhase.idle:
        case EmergencyPhase.cancelled:
        case EmergencyPhase.completed:
        case EmergencyPhase.error:
          showAlert = false;
          break;
      }
    });

    if (state.phase == EmergencyPhase.error && state.errorMessage != null) {
      _showTestError(state.errorMessage!);
    }
  }

  // Toggle Monitoring
  void toggleMonitoring() {
    unawaited(_toggleMonitoring());
  }

  Future<void> _toggleMonitoring() async {
    final bridge = NativeBridge.instance;

    if (isMonitoring) {
      await _nativeEvents?.cancel();
      _nativeEvents = null;
      await bridge.stop();
      if (!mounted) return;
      setState(() {
        isMonitoring = false;
        speedKmh = null;
        _lastSpeedAtMs = null;
        lastLat = null;
        lastLng = null;
        lastPredictionLabel = null;
        _nativeStatus = const <String, dynamic>{};
      });
      return;
    }

    final granted = await bridge.requestPermissions();
    if (!mounted) return;
    _subscribeToNative(bridge);
    await bridge.refreshStatus();
    await bridge.start(speedGate: useSpeedGate);
    if (!mounted) return;
    setState(() => isMonitoring = true);

    if (!granted && bridge.isSupported) {
      _showTestError(
        tr(
          'لم يتم منح كل الأذونات، قد لا تعمل بعض المستشعرات.',
          'Some permissions were not granted; some sensors may not work.',
        ),
      );
    }
  }

  void _subscribeToNative(NativeBridge bridge) {
    unawaited(_nativeEvents?.cancel());
    _nativeEvents = bridge.events.listen(
      _onNativeEvent,
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Native events error: $error');
      },
    );
  }

  void _onNativeEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    switch (event['type']) {
      case 'status':
        setState(() {
          _nativeStatus = Map<String, dynamic>.from(event);
          isMonitoring = event['monitoring'] == true;
        });
        break;
      case 'speed':
        setState(() {
          speedKmh = (event['speedKmh'] as num?)?.toDouble();
          _lastSpeedAtMs = DateTime.now().millisecondsSinceEpoch;
          lastLat = (event['lat'] as num?)?.toDouble();
          lastLng = (event['lon'] as num?)?.toDouble();
        });
        break;
      case 'sensor':
        setState(() {
          _nativeStatus = <String, dynamic>{..._nativeStatus, ...event};
        });
        break;
      case 'prediction':
        setState(() {
          lastPredictionLabel = event['label'] as String?;
          _nativeStatus = <String, dynamic>{..._nativeStatus, ...event};
        });
        break;
      case 'crash':
        final controller = _emergency;
        if (controller != null) {
          unawaited(controller.startFromNative(event));
        }
        break;
      case 'modelError':
        setState(() {
          _nativeStatus = <String, dynamic>{
            ..._nativeStatus,
            'modelError': event['message'],
          };
        });
        break;
      case 'falseAlarm':
        break;
      default:
        break;
    }
  }

  // Start the simulated System Test (Phase 10).
  //
  // Records a real Accident record (source = testButton), starts the countdown
  // with the persisted setting, and on expiry creates the initial alerts and
  // hands them to the simulated sender. No SMS is sent.
  Future<void> startAccidentAlert() async {
    final controller = _emergency;
    if (controller == null) {
      // Demo-only fallback for the original widget test (no LocalData).
      setState(() {
        showAlert = true;
        alertSeconds = countdownSeconds;
      });
      _runDemoAlertTimer();
      return;
    }

    final started = await controller.startTest();
    if (!started && mounted) {
      _showTestError(
        controller.state.errorMessage ??
            tr(
              'تعذر بدء اختبار الحادث.',
              'Could not start the test accident.',
            ),
      );
    }
  }

  void _runDemoAlertTimer() {
    _demoTimer?.cancel();
    var seconds = alertSeconds;
    _demoTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (seconds > 1) {
        seconds--;
        setState(() => alertSeconds = seconds);
      } else {
        timer.cancel();
        setState(() {
          alertSeconds = 0;
          showAlert = false;
          selectedIndex = 4;
        });
      }
    });
  }

  void _showTestError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: red),
    );
  }

  Future<void> _runEmergencyAction(Future<void> Function() action) async {
    if (_emergencyActionBusy) return;
    if (mounted) setState(() => _emergencyActionBusy = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _emergencyActionBusy = false);
      } else {
        _emergencyActionBusy = false;
      }
    }
  }

  Future<bool> _confirmEmergencyAction({
    required String title,
    required String message,
    required String confirmLabel,
    Color confirmColor = red,
  }) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            Semantics(
              button: true,
              child: TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(tr('رجوع', 'Back')),
              ),
            ),
            Semantics(
              button: true,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: confirmColor,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(confirmLabel),
              ),
            ),
          ],
        );
      },
    );
    return result == true;
  }

  // Cancel the simulated test and mark the accident cancelled.
  Future<void> cancelAlert() async {
    await _runEmergencyAction(() async {
      final controller = _emergency;
      if (controller != null) {
        final result = await controller.cancel();
        if (!mounted) return;
        if (result.isCompleted || result.isAlreadyCompleted) return;
        _showTestError(
          result.message ??
              tr('تعذر إلغاء التنبيه.', 'Could not cancel alert.'),
        );
        return;
      }

      _demoTimer?.cancel();
      if (!mounted) return;
      setState(() {
        showAlert = false;
        alertSeconds = countdownSeconds;
      });
    });
  }

  /// The user confirms they need help before the countdown ends.
  Future<void> confirmHelp() async {
    final confirmed = await _confirmEmergencyAction(
      title: tr('تأكيد طلب المساعدة', 'Confirm help request'),
      message: tr(
        'سيتم تسجيل حالة الطوارئ وتجهيز تنبيهات جهات الاتصال. لن يتم إرسال SMS تلقائياً؛ سيفتح تطبيق الرسائل للتأكيد.',
        'This will record the emergency and prepare contact alerts. SMS is not sent automatically; your SMS app will open for confirmation.',
      ),
      confirmLabel: tr('تأكيد المساعدة', 'Confirm help'),
    );
    if (!confirmed) return;
    await _runEmergencyAction(() async {
      final result = await _emergency?.confirmHelp();
      if (!mounted || result == null) return;
      if (result.isCompleted || result.isAlreadyCompleted) return;
      _showTestError(
        result.message ??
            tr('تعذر تأكيد طلب المساعدة.', 'Could not confirm help.'),
      );
    });
  }

  /// The user is safe after alerts went out.
  Future<void> completeEmergency() async {
    final confirmed = await _confirmEmergencyAction(
      title: tr('تأكيد أنك بخير', 'Confirm you are safe'),
      message: tr(
        'سيتم إغلاق حالة الطوارئ الحالية ووضع علامة أنك بخير.',
        'This will close the current emergency and mark you as safe.',
      ),
      confirmLabel: tr('أنا بخير', 'I am safe'),
      confirmColor: green,
    );
    if (!confirmed) return;
    await _runEmergencyAction(() async {
      final result = await _emergency?.complete();
      if (!mounted || result == null) return;
      if (result.isCompleted || result.isAlreadyCompleted) return;
      _showTestError(
        result.message ??
            tr('تعذر إغلاق حالة الطوارئ.', 'Could not complete emergency.'),
      );
    });
  }

  /// Clears a finished/cancelled emergency and returns to the idle screen.
  Future<void> resetEmergency() async {
    await _runEmergencyAction(() async {
      await _emergency?.reset();
    });
  }

  Future<void> sendAlertViaSms(EmergencyAlert alert) async {
    await _runEmergencyAction(() async {
      final controller = _emergency;
      if (controller == null) return;
      final result = await controller.sendAlertViaSms(alert);
      if (!mounted) return;
      if (result.isCompleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'تم فتح تطبيق الرسائل. لم يتم الإرسال بعد؛ يجب تأكيد الإرسال من تطبيق SMS.',
                'SMS composer opened. Message was not sent yet; confirm sending in your SMS app.',
              ),
            ),
          ),
        );
        return;
      }
      if (result.isAlreadyCompleted) return;
      final message = result.message ??
          tr('تعذر فتح تطبيق الرسائل.', 'Could not open the SMS app.');
      _showTestError(message);
    });
  }

  Future<void> sendPendingAlertsSequentially() async {
    await _runEmergencyAction(() async {
      final controller = _emergency;
      if (controller == null) return;
      final result = await controller.sendPendingAlertsSequentially();
      if (!mounted) return;
      if (result.isCompleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'تم فتح تطبيق الرسائل لمستلم واحد. بعد الإرسال ارجع واضغط متابعة للمستلم التالي.',
                'Opened SMS composer for one recipient. After sending, return and continue for the next.',
              ),
            ),
          ),
        );
      } else if (!result.isAlreadyCompleted && result.message != null) {
        _showTestError(result.message!);
      }
    });
  }

  void toggleEmergencyContact(String id) {
    _emergency?.toggleContact(id);
  }

  void selectAllEmergencyContacts() {
    _emergency?.selectAllContacts();
  }

  // Navigation
  void changeTab(int index) {
    if (showAlert) return;
    if (index == 4) _emergency?.refreshContacts();
    setState(() {
      selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              const Icon(
                Icons.directions_car,
                color: green,
                size: 27,
              ),
              const SizedBox(width: 9),
              Text(
                'Risk Drive',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 21,
                ),
              ),
            ],
          ),
          actions: [
            if (widget.auth?.currentUser != null && widget.localData != null)
              IconButton(
                tooltip: tr('الحساب', 'Account'),
                icon: const Icon(
                  Icons.person_outline_rounded,
                  color: green,
                  size: 25,
                ),
                onPressed: () {
                  final auth = widget.auth;
                  final localData = widget.localData;
                  final user = auth?.currentUser;
                  if (auth == null || localData == null || user == null) {
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AccountScreen(
                        auth: auth,
                        localData: localData,
                        user: user,
                        sync: widget.sync,
                        isDark: widget.isDark,
                        isArabic: widget.isArabic,
                      ),
                    ),
                  );
                },
              ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Icon(
                Icons.shield_outlined,
                color: green,
                size: 25,
              ),
            ),
          ],
        ),

        // Main Body
        body: showAlert
            ? accidentAlertScreen()
            : IndexedStack(
                index: selectedIndex,
                children: [
                  homeScreen(),
                  monitoringScreen(),
                  historyScreen(),
                  settingsScreen(),
                  emergencyScreen(),
                ],
              ),

        // Bottom Navigation
        bottomNavigationBar: showAlert
            ? null
            : BottomNavigationBar(
                currentIndex: selectedIndex,
                onTap: changeTab,
                items: [
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.home_outlined),
                    activeIcon: const Icon(Icons.home),
                    label: tr('الرئيسية', 'Home'),
                  ),
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.monitor_heart_outlined),
                    label: tr('المراقبة', 'Monitoring'),
                  ),
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.history),
                    label: tr('السجل', 'History'),
                  ),
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.settings_outlined),
                    label: tr('الإعدادات', 'Settings'),
                  ),
                  BottomNavigationBarItem(
                    icon: const Icon(Icons.emergency_outlined),
                    label: tr('الطوارئ', 'Emergency'),
                  ),
                ],
              ),
      ),
    );
  }
}
