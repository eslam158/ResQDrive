import 'dart:async';
import 'package:flutter/material.dart';
import 'services/native_bridge.dart';

part 'screens/home_screen.dart';
part 'screens/monitoring_screen.dart';
part 'screens/accident_alert_screen.dart';
part 'screens/emergency_screen.dart';
part 'screens/history_screen.dart';
part 'screens/settings_screen.dart';
part 'widgets/reusable_widgets.dart';

// ============================================================================
// Speed gate for the native monitoring pipeline.
//   false -> sensors are ALWAYS on (desk / indoor testing).
//   true  -> sensors only run while GPS speed >= ~25 km/h (real driving, saves battery).
// Set to true before the real demo / real driving test.
// ============================================================================
const bool kUseSpeedGate = false;

void main() {
  runApp(const RiskDriveApp());
}

class RiskDriveApp extends StatefulWidget {
  const RiskDriveApp({super.key});

  @override
  State<RiskDriveApp> createState() => _RiskDriveAppState();
}

class _RiskDriveAppState extends State<RiskDriveApp> {
  bool isDark = true;
  bool isArabic = true;

  static const Color green = Color(0xFF16A36A);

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
      home: MainScreen(
        isDark: isDark,
        isArabic: isArabic,
        onThemeChanged: (value) {
          setState(() => isDark = value);
        },
        onLanguageChanged: (value) {
          setState(() => isArabic = value);
        },
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  final bool isDark;
  final bool isArabic;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<bool> onLanguageChanged;

  const MainScreen({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.onThemeChanged,
    required this.onLanguageChanged,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // Navigation
  int selectedIndex = 0;

  // Monitoring
  bool isMonitoring = false;

  // Live data coming from Kotlin (see services/native_bridge.dart)
  final NativeBridge bridge = NativeBridge.instance;
  StreamSubscription<Map<String, dynamic>>? nativeSub;
  Map<String, dynamic> nativeStatus = {};
  double speedKmh = 0;
  bool gpsConnected = false;
  String? lastPredictionLabel;
  bool lastPredictionVerified = false;

  // Accident Alert
  bool showAlert = false;
  int alertSeconds = 20;
  Timer? alertTimer;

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
    nativeSub = bridge.events.listen(onNativeEvent, onError: (_) {});
    bridge.refreshStatus();
  }

  @override
  void dispose() {
    nativeSub?.cancel();
    alertTimer?.cancel();
    super.dispose();
  }

  // Toggle Monitoring (starts / stops the native pipeline; falls back to a
  // local flag on web / iOS / desktop)
  Future<void> toggleMonitoring() async {
    if (!bridge.isSupported) {
      setState(() => isMonitoring = !isMonitoring);
      return;
    }
    if (isMonitoring) {
      await bridge.stop();
    } else {
      await bridge.requestPermissions(); // GPS is optional: sensors start anyway
      await bridge.start(speedGate: kUseSpeedGate);
    }
    // the real state comes back through the "status" event
  }

  // Events coming from Kotlin
  void onNativeEvent(Map<String, dynamic> e) {
    if (!mounted) return;
    switch (e['type']) {
      case 'status':
        setState(() {
          nativeStatus = e;
          isMonitoring = e['monitoring'] == true;
          if (e['locationPermission'] != true || e['gpsEnabled'] != true) {
            gpsConnected = false;
          }
        });
        break;
      case 'speed':
        setState(() {
          speedKmh = (e['speedKmh'] as num).toDouble();
          gpsConnected = true;
        });
        break;
      case 'prediction':
        setState(() {
          lastPredictionLabel = e['label'] as String?;
          lastPredictionVerified = e['specVerified'] == true;
        });
        break;
      case 'crash':
        if (isMonitoring && !showAlert) startAccidentAlert();
        break;
      default:
        break; // impact / falseAlarm / sensor / modelError: not shown yet
    }
  }

  String get accelLabel => bridge.isSupported
      ? (nativeStatus['hasAccelerometer'] == true
          ? (nativeStatus['sensorsActive'] == true
              ? tr('يعمل', 'Active')
              : tr('جاهز', 'Ready'))
          : tr('غير متوفر', 'Unavailable'))
      : tr('بيانات تجريبية', 'Demo Data');

  String get gyroLabel => bridge.isSupported
      ? (nativeStatus['hasGyroscope'] == true
          ? (nativeStatus['sensorsActive'] == true
              ? tr('يعمل', 'Active')
              : tr('جاهز', 'Ready'))
          : tr('غير متوفر', 'Unavailable'))
      : tr('بيانات تجريبية', 'Demo Data');

  String get gpsLabel => bridge.isSupported
      ? (gpsConnected
          ? tr('متصل', 'Connected')
          : tr('غير متصل', 'Not Connected'))
      : tr('بيانات تجريبية', 'Demo Data');

  String get speedLabel => '${speedKmh.toStringAsFixed(0)} km/h';

  // Start Accident Alert
  void startAccidentAlert() {
    alertTimer?.cancel();

    setState(() {
      showAlert = true;
      alertSeconds = 20;
    });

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

          setState(() {
            alertSeconds = 0;
            showAlert = false;
            selectedIndex = 4;
          });
        }
      },
    );
  }

  // Cancel Accident Alert
  void cancelAlert() {
    bridge.stopAlarm(); // flash + voice off
    alertTimer?.cancel();

    setState(() {
      showAlert = false;
      alertSeconds = 20;
    });
  }

  // Navigation
  void changeTab(int index) {
    alertTimer?.cancel();

    setState(() {
      selectedIndex = index;
      showAlert = false;
      alertSeconds = 20;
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
          actions: const [
            Padding(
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
