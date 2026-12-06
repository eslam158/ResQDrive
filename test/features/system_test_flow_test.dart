import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/main.dart';

import 'memory_local_data.dart';

void main() {
  late Directory tempDir;
  late LocalData local;

  setUp(() async {
    await Hive.close();
    tempDir = await Directory.systemTemp.createTemp('resqdrive_system_test_');
    local = await openMemoryLocalData(tempDir.path);
    // Keep the simulated countdown short.
    await local.settings.update((settings) => settings.copyWith(countdownSec: 5));
    final contact = await local.contacts.add('Mona', '01234567890');
    expect(contact.isSuccess, isTrue, reason: contact.error?.toString());
  });

  tearDown(() async {
    await Hive.close();
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {
      // Best effort: a pending snapshot write may still hold the directory.
    }
  });

  Widget app() => MaterialApp(
        home: MainScreen(
          isDark: false,
          isArabic: false,
          localData: local,
          onThemeChanged: (_) {},
          onLanguageChanged: (_) {},
        ),
      );

  /// Runs real async rounds so Hive writes started by a widget callback can
  /// finish, then flushes their continuations with a pump.
  Future<void> settleWrites(WidgetTester tester, {int rounds = 4}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> tapAndWait(
    WidgetTester tester,
    Finder finder, {
    int rounds = 4,
  }) async {
    await tester.tap(finder);
    await tester.pump();
    await settleWrites(tester, rounds: rounds);
  }

  Future<void> tapNavIcon(WidgetTester tester, IconData icon) async {
    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.byIcon(icon),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMonitoring(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tapNavIcon(tester, Icons.monitor_heart_outlined);
  }

  Future<void> tapSystemTest(WidgetTester tester) async {
    final finder = find.text('Test Accident Alert');
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    // Two sequential writes (recordDetected, markCountdownStarted).
    await tapAndWait(tester, finder, rounds: 6);
  }

  Future<void> waitForCountdown(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    // markAlertTriggered, createForAccident, then claim+markSent per alert.
    await settleWrites(tester, rounds: 10);
  }

  testWidgets(
      'System Test records an accident and marks simulated alerts sent',
      (tester) async {
    await tester.runAsync(() async {
      await local.trips.start();
    });

    await openMonitoring(tester);
    await tapSystemTest(tester);

    // The alert screen is clearly labelled as a simulation.
    expect(find.text('Simulated — no SMS is sent'), findsOneWidget);
    expect(find.text('Possible Accident Detected!'), findsOneWidget);

    await waitForCountdown(tester);

    final accidents = local.accidents.all();
    expect(accidents, hasLength(1));
    final accident = accidents.single;
    expect(accident.detectionSource, DetectionSource.testButton);
    expect(accident.eventClass, EventClass.crash);
    expect(accident.status, AccidentStatus.alertTriggered);
    expect(accident.alertSummary, AlertSummary.sent);

    final alerts = local.alerts.forAccident(accident.id);
    expect(alerts, hasLength(1));
    expect(alerts.single.status, AlertStatus.sentToCarrier);

    // History shows both the trip and the simulated accident.
    await tapNavIcon(tester, Icons.history);

    expect(find.text('Alert triggered · Alerts sent'), findsOneWidget);
    expect(find.text('Simulated test — no SMS sent'), findsOneWidget);
    expect(find.text('Active'), findsWidgets);
  });

  testWidgets('cancelling System Test marks the accident cancelled',
      (tester) async {
    await openMonitoring(tester);
    await tapSystemTest(tester);

    final okButton = find.text('I am OK');
    expect(okButton, findsOneWidget);
    await tester.ensureVisible(okButton);
    await tester.pumpAndSettle();

    await tapAndWait(tester, okButton, rounds: 4);

    final accidents = local.accidents.all();
    expect(accidents, hasLength(1));
    expect(accidents.single.status, AccidentStatus.cancelled);
    expect(local.alerts.forAccident(accidents.single.id), isEmpty);

    // Back on Monitoring, no alert screen.
    expect(find.text('Test Accident Alert'), findsOneWidget);
  });
}
