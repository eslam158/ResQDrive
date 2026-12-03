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
import 'features/system_test/simulated_alert_sender.dart';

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
        (current) =>
            current.copyWith(languageCode: value ? 'ar' : 'en'),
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

class _MainScreenState extends State<MainScreen> {
  // Navigation
  int selectedIndex = 0;

  // Monitoring
  bool isMonitoring = false;

  // Accident Alert
  bool showAlert = false;
  late int alertSeconds;
  Timer? alertTimer;

  /// Set only while the Phase 10 simulated System Test is running.
  String? _testAccidentId;

  bool get isSimulatedTest => _testAccidentId != null;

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
  }

  @override
  void dispose() {
    alertTimer?.cancel();
    super.dispose();
  }

  // Toggle Monitoring
  void toggleMonitoring() {
    setState(() {
      isMonitoring = !isMonitoring;
    });
  }

  // Start the simulated System Test (Phase 10).
  //
  // Records a real Accident record (source = testButton), starts the countdown
  // with the persisted setting, and on expiry creates the initial alerts and
  // hands them to the simulated sender. No SMS is sent.
  Future<void> startAccidentAlert() async {
    alertTimer?.cancel();
    final local = widget.localData;

    if (local == null) {
      // Demo-only fallback for the original widget test (no LocalData).
      setState(() {
        showAlert = true;
        alertSeconds = countdownSeconds;
      });
      _runAlertTimer();
      return;
    }
    if (_testAccidentId != null) return;

    final countdown = local.settings.current.safeCountdownSec;
    final Accident accident;
    try {
      accident = await local.accidents.recordDetected(
        const DetectionResult(
          eventClass: EventClass.crash,
          confidence: 1.0,
          severity: Severity.severe,
          detectionSource: DetectionSource.testButton,
        ),
      );
    } catch (error) {
      _showTestError(
        tr(
          'تعذر تسجيل اختبار الحادث: $error',
          'Could not record the test accident: $error',
        ),
      );
      return;
    }

    final started =
        await local.accidents.markCountdownStarted(accident.id, countdown);
    if (!mounted) return;
    if (!started) {
      _showTestError(
        tr(
          'تعذر بدء العد التنازلي لهذا الاختبار.',
          'Could not start the countdown for this test.',
        ),
      );
      return;
    }

    setState(() {
      _testAccidentId = accident.id;
      showAlert = true;
      alertSeconds = countdown;
    });
    _runAlertTimer();
  }

  void _runAlertTimer() {
    alertTimer?.cancel();
    alertTimer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (alertSeconds > 1) {
          setState(() {
            alertSeconds--;
          });
        } else {
          timer.cancel();
          unawaited(_finishAlert());
        }
      },
    );
  }

  Future<void> _finishAlert() async {
    final local = widget.localData;
    final id = _testAccidentId;

    if (local != null && id != null) {
      final triggered = await local.accidents.markAlertTriggered(
        id,
        TriggerReason.countdownExpired,
      );
      if (triggered) {
        final accident = local.accidents.byId(id);
        if (accident != null) {
          final alerts = await local.alerts.createForAccident(
            accident,
            local.contacts.activeOrdered(),
            _simulatedMessage(accident),
          );
          await SimulatedAlertSender(local.alerts).send(alerts);
        }
      }
    }

    if (!mounted) return;
    setState(() {
      alertSeconds = 0;
      showAlert = false;
      selectedIndex = 4;
      _testAccidentId = null;
    });
  }

  String _simulatedMessage(Accident accident) {
    final when = _formatDateTime(accident.detectedAt);
    return tr(
      'تنبيه محاكاة (اختبار) — حادث ${accident.referenceCode} في $when. '
          'لم يتم إرسال SMS.',
      'SIMULATED TEST ALERT — accident ${accident.referenceCode} at $when. '
          'No SMS was sent.',
    );
  }

  void _showTestError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: red),
    );
  }

  // Cancel the simulated test and mark the accident cancelled.
  Future<void> cancelAlert() async {
    alertTimer?.cancel();
    final local = widget.localData;
    final id = _testAccidentId;

    if (local != null && id != null) {
      await local.accidents.cancel(id);
    }

    if (!mounted) return;
    setState(() {
      showAlert = false;
      alertSeconds = countdownSeconds;
      _testAccidentId = null;
    });
  }

  // Navigation
  void changeTab(int index) {
    if (_testAccidentId != null) {
      unawaited(cancelAlert());
    }
    alertTimer?.cancel();

    setState(() {
      selectedIndex = index;
      showAlert = false;
      alertSeconds = countdownSeconds;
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
