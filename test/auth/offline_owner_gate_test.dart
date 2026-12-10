import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/storage_keys.dart';
import 'package:risk_drive/features/auth/auth_backend.dart';
import 'package:risk_drive/features/auth/auth_gate.dart';
import 'package:risk_drive/features/auth/auth_repository.dart';
import 'package:risk_drive/features/auth/auth_user.dart';

class FakeAuthBackend implements AuthBackend {
  FakeAuthBackend({this.user});

  AppUser? user;
  int signOutCalls = 0;
  int deleteCalls = 0;

  final StreamController<AppUser?> _changes =
      StreamController<AppUser?>.broadcast();

  void emit(AppUser? next) {
    user = next;
    _changes.add(next);
  }

  @override
  AppUser? get currentUser => user;

  @override
  Stream<AppUser?> get authChanges => _changes.stream;

  @override
  Future<AppUser> signUp(
    String email,
    String password, {
    String? displayName,
  }) async {
    final next = AppUser(
      id: 'new-user',
      email: email,
      displayName: displayName,
    );
    emit(next);
    return next;
  }

  @override
  Future<AppUser> signIn(String email, String password) async {
    final next = user;
    if (next == null) {
      throw const AuthBackendException(AuthBackendError.invalidCredentials);
    }
    emit(next);
    return next;
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emit(null);
  }

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    emit(null);
  }

  Future<void> close() => _changes.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const user = AppUser(
    id: 'user-a',
    email: 'a@example.com',
    displayName: 'A',
  );

  group('AuthGate offline-owner Home', () {
    late Directory tempDir;
    late LocalData local;
    late FakeAuthBackend backend;
    late AuthRepository auth;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_gate_');
      local = await LocalData.open(directory: tempDir.path);
      backend = FakeAuthBackend();
      auth = AuthRepository(backend: backend, localData: local);
    });

    tearDown(() async {
      await auth.dispose();
      await backend.close();
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Widget gate() {
      return MaterialApp(
        home: AuthGate(
          auth: auth,
          localData: local,
          isDark: true,
          isArabic: false,
          authenticatedBuilder: (currentUser, signIn) => Scaffold(
            body: Text(currentUser == null ? 'offline-home' : 'signed-home'),
          ),
        ),
      );
    }

    testWidgets('no session + ownerUserId opens Home with a sign-in banner',
        (tester) async {
      // Hive writes must run outside the widget test's fake-async zone.
      await tester.runAsync(() => local.setOwnerUserId(user.id));

      await tester.pumpWidget(gate());
      await tester.pump();

      expect(find.text('offline-home'), findsOneWidget);
      expect(find.textContaining('Sign in to sync'), findsOneWidget);
      expect(find.text('Log in'), findsNothing);

      await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // The banner opens the normal login screen (which has a back action).
      expect(find.text('Log in'), findsWidgets);
      expect(find.textContaining('Sign in to sync'), findsNothing);
    });

    testWidgets('no session and no owner shows Login, not Home',
        (tester) async {
      await tester.pumpWidget(gate());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('offline-home'), findsNothing);
      expect(find.textContaining('Sign in to sync'), findsNothing);
      expect(find.text('Log in'), findsWidgets);
    });
  });

  group('AuthRepository Phase 6/7 ordering', () {
    late Directory tempDir;
    late LocalData local;
    late FakeAuthBackend backend;
    late AuthRepository auth;
    late int monitoringStops;
    late int finalPushes;
    late bool stoppedWhileDataExisted;
    late bool pushedWhileDataExisted;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_auth_order_');
      local = await LocalData.open(directory: tempDir.path);
      backend = FakeAuthBackend(user: user);
      monitoringStops = 0;
      finalPushes = 0;
      stoppedWhileDataExisted = false;
      pushedWhileDataExisted = false;
      auth = AuthRepository(
        backend: backend,
        localData: local,
        onMonitoringStop: () async {
          monitoringStops++;
          stoppedWhileDataExisted = local.contacts.all().isNotEmpty;
        },
        finalPush: () async {
          finalPushes++;
          pushedWhileDataExisted = local.contacts.all().isNotEmpty;
        },
      );
    });

    tearDown(() async {
      await auth.dispose();
      await backend.close();
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Future<void> seedContact() async {
      final result = await local.contacts.add('Mona', '01200000000');
      expect(result.isSuccess, isTrue, reason: result.error?.toString());
    }

    test('sign-out final-pushes and stops monitoring before wiping (S11)',
        () async {
      await seedContact();

      final result = await auth.signOut(
        wipeLocalData: true,
        discardUnsynced: true,
      );

      expect(result.isSuccess, isTrue);
      expect(finalPushes, 1);
      expect(monitoringStops, 1);
      expect(pushedWhileDataExisted, isTrue);
      expect(stoppedWhileDataExisted, isTrue);
      expect(local.contacts.all(), isEmpty);
      expect(local.ownerUserId, isNull);
      expect(
        File(p.join(tempDir.path, NativeFiles.emergencySnapshot)).existsSync(),
        isFalse,
      );
      expect(backend.signOutCalls, 1);
    });

    test('a different user signing in wipes the previous owner first (S10)',
        () async {
      await seedContact();
      await local.setOwnerUserId('previous-user');

      backend.user = const AppUser(id: 'new-user', email: 'b@example.com');
      final result = await auth.signIn('b@example.com', 'secret1');

      expect(result.isSuccess, isTrue);
      expect(local.contacts.all(), isEmpty);
      expect(local.ownerUserId, 'new-user');
      expect(auth.currentUser!.id, 'new-user');
    });
  });
}
