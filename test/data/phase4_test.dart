import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';

/// Fake SMS sender used to prove the emergency path never waits for the DB.
class _FakeSender {
  final List<String> calls = <String>[];

  void send(String phoneE164) => calls.add(phoneE164);
}

abstract class _AlertStore {
  Future<void> createInitialAlerts(List<String> phones);
}

/// Simulates a database write that never completes (the 10 s hang case).
class _HangingAlertStore implements _AlertStore {
  final Completer<void> _completer = Completer<void>();
  bool started = false;

  bool get finished => _completer.isCompleted;

  @override
  Future<void> createInitialAlerts(List<String> phones) {
    started = true;
    return _completer.future;
  }

  void complete() {
    if (!_completer.isCompleted) _completer.complete();
  }
}

/// Simulates a database that throws on every write.
class _ThrowingAlertStore implements _AlertStore {
  bool started = false;

  @override
  Future<void> createInitialAlerts(List<String> phones) async {
    started = true;
    throw StateError('database unavailable');
  }
}

/// Mirrors the emergency contract in docs/04 §1 and docs/05 §D:
/// read settings/contacts from memory synchronously, call the sender
/// immediately, then fire the database write with `unawaited`.
class _EmergencyFlow {
  _EmergencyFlow({
    required this.readSettings,
    required this.readContacts,
    required this.store,
    required this.sender,
    required this.onDbError,
  });

  final AppSettings Function() readSettings;
  final List<EmergencyContact> Function() readContacts;
  final _AlertStore store;
  final _FakeSender sender;
  final void Function(Object error) onDbError;

  void trigger() {
    // 1. Synchronous, in-memory reads only (never `await` here).
    readSettings();
    final recipients = readContacts();

    // 2. The sender runs before the database write is even started.
    for (final contact in recipients) {
      sender.send(contact.phoneE164);
    }

    // 3. Fire-and-forget persistence; failures are logged, never rethrown.
    unawaited(
      store
          .createInitialAlerts(
            recipients
                .map((contact) => contact.phoneE164)
                .toList(growable: false),
          )
          .then<void>(
        (_) {},
        onError: (Object error) => onDbError(error),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('D. Emergency path is non-blocking', () {
    late Directory tempDir;
    late LocalData local;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_phase4_');
      local = await LocalData.open(directory: tempDir.path);
      expect((await local.contacts.add('Mona', '01200000000')).isSuccess,
          isTrue);
      expect((await local.contacts.add('Ali', '01000000000')).isSuccess,
          isTrue);
    });

    tearDown(() async {
      // Let the fire-and-forget snapshot writes settle before closing Hive.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('D: the sender is called immediately while the database hangs',
        () async {
      final sender = _FakeSender();
      final store = _HangingAlertStore();
      final errors = <Object>[];
      final flow = _EmergencyFlow(
        readSettings: () => local.settings.current,
        readContacts: () => local.contacts.activeOrdered(),
        store: store,
        sender: sender,
        onDbError: errors.add,
      );

      final stopwatch = Stopwatch()..start();
      flow.trigger();
      stopwatch.stop();

      expect(sender.calls, ['+201200000000', '+201000000000']);
      expect(store.started, isTrue);
      // The write is still pending; the sender did not wait for it.
      expect(store.finished, isFalse);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));

      store.complete();
      await Future<void>.delayed(Duration.zero);
      expect(errors, isEmpty);
    });

    test('D: the sender is still called when the database throws and the '
        'failure is logged', () async {
      final sender = _FakeSender();
      final store = _ThrowingAlertStore();
      final flow = _EmergencyFlow(
        readSettings: () => local.settings.current,
        readContacts: () => local.contacts.activeOrdered(),
        store: store,
        sender: sender,
        onDbError: (error) => unawaited(
          local.logs.add(
            'emergency',
            'Initial alert write failed: $error',
            level: LogLevel.error,
          ),
        ),
      );

      final stopwatch = Stopwatch()..start();
      flow.trigger();
      stopwatch.stop();

      expect(sender.calls, ['+201200000000', '+201000000000']);
      expect(store.started, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final entries = await local.logs.all();
      expect(
        entries.any((entry) =>
            entry.tag == 'emergency' &&
            entry.level == LogLevel.error &&
            entry.message.contains('database unavailable')),
        isTrue,
      );
    });
  });
}
