import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/storage_keys.dart';
import 'package:risk_drive/features/auth/auth_backend.dart';
import 'package:risk_drive/features/auth/auth_repository.dart';
import 'package:risk_drive/features/auth/auth_user.dart';

class FakeAuthBackend implements AuthBackend {
  FakeAuthBackend({this.user});

  AppUser? user;
  AuthBackendException? signInError;
  AuthBackendException? signUpError;
  AuthBackendException? resetError;
  AuthBackendException? deleteError;

  int signInCalls = 0;
  int signUpCalls = 0;
  int signOutCalls = 0;
  int deleteCalls = 0;
  int resetCalls = 0;

  String? lastDisplayName;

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
    signUpCalls++;
    lastDisplayName = displayName;
    final error = signUpError;
    if (error != null) throw error;
    final next = AppUser(
      id: 'new-user',
      email: email,
      displayName: displayName,
    );
    user = next;
    _changes.add(next);
    return next;
  }

  @override
  Future<AppUser> signIn(String email, String password) async {
    signInCalls++;
    final error = signInError;
    if (error != null) throw error;
    final next = user;
    if (next == null) {
      throw const AuthBackendException(AuthBackendError.invalidCredentials);
    }
    _changes.add(next);
    return next;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetCalls++;
    final error = resetError;
    if (error != null) throw error;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emit(null);
  }

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    final error = deleteError;
    if (error != null) throw error;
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

  group('AuthRepository', () {
    late Directory tempDir;
    late LocalData local;
    late FakeAuthBackend backend;
    late AuthRepository auth;
    late int monitoringStops;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_auth_');
      local = await LocalData.open(directory: tempDir.path);
      backend = FakeAuthBackend(user: user);
      monitoringStops = 0;
      auth = AuthRepository(
        backend: backend,
        localData: local,
        onMonitoringStop: () async {
          monitoringStops++;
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

    Future<EmergencyContact> seedContact() async {
      final result = await local.contacts.add('Mona', '01200000000');
      expect(result.isSuccess, isTrue, reason: result.error?.toString());
      return result.value;
    }

    File snapshotFile() =>
        File(p.join(tempDir.path, NativeFiles.emergencySnapshot));

    test('currentUser comes from the cached session (works offline)', () {
      expect(auth.currentUser, user);
      expect(backend.signInCalls, 0);
    });

    test('signIn adopts the user and records ownerUserId', () async {
      backend.user = user;

      final result = await auth.signIn('a@example.com', 'secret1');

      expect(result.isSuccess, isTrue);
      expect(result.value.id, user.id);
      expect(local.ownerUserId, user.id);
      expect(auth.currentUser, user);
    });

    test('a different user on the same phone wipes local data first', () async {
      await seedContact();
      await local.setOwnerUserId('previous-user');
      expect(local.contacts.all(), isNotEmpty);

      backend.user = const AppUser(id: 'new-user', email: 'b@example.com');
      final result = await auth.signIn('b@example.com', 'secret1');

      expect(result.isSuccess, isTrue);
      expect(local.contacts.all(), isEmpty);
      expect(local.ownerUserId, 'new-user');
    });

    test('signUp forwards displayName and adopts the account', () async {
      backend.user = null;

      final result = await auth.signUp(
        'new@example.com',
        'secret1',
        displayName: 'New Driver',
      );

      expect(result.isSuccess, isTrue);
      expect(backend.lastDisplayName, 'New Driver');
      expect(local.ownerUserId, 'new-user');
      expect(result.value.displayName, 'New Driver');
    });

    test('offline sign-in returns authOffline without touching local data',
        () async {
      backend.signInError =
          const AuthBackendException(AuthBackendError.offline);

      final result = await auth.signIn('a@example.com', 'secret1');

      expect(result.isFailure, isTrue);
      expect(result.error!.code, ResultErrorCode.authOffline);
      expect(local.ownerUserId, isNull);
    });

    test('a spurious backend sign-out does not log the user out', () async {
      final seen = <AppUser?>[];
      final sub = auth.authChanges().listen(seen.add);
      await Future<void>.delayed(Duration.zero);

      // Simulates an offline refresh failure / provider signedOut event.
      backend.emit(null);
      await Future<void>.delayed(Duration.zero);

      expect(auth.currentUser, user);
      expect(seen, isNotEmpty);
      expect(seen.last, user);

      await sub.cancel();
    });

    test('signOut warns when local data was never synced', () async {
      await seedContact();
      expect(local.hasUnsyncedLocalData, isTrue);

      final result = await auth.signOut();

      expect(result.isFailure, isTrue);
      expect(result.error!.code, ResultErrorCode.authUnsyncedData);
      expect(backend.signOutCalls, 0);
      expect(monitoringStops, 0);
      expect(local.contacts.all(), isNotEmpty);
    });

    test('signOut discarding unsynced data wipes Hive and the snapshot',
        () async {
      final contact = await seedContact();
      await local.flush();
      expect(snapshotFile().existsSync(), isTrue);

      final result = await auth.signOut(
        wipeLocalData: true,
        discardUnsynced: true,
      );

      expect(result.isSuccess, isTrue);
      expect(backend.signOutCalls, 1);
      expect(monitoringStops, 1);
      expect(auth.currentUser, isNull);
      expect(local.ownerUserId, isNull);
      expect(local.contacts.all(), isEmpty);
      expect(local.contacts.byId(contact.id), isNull);
      expect(snapshotFile().existsSync(), isFalse);
    });

    test('deleteAccount deletes the cloud user, then wipes this phone',
        () async {
      await seedContact();

      final result = await auth.deleteAccount();

      expect(result.isSuccess, isTrue);
      expect(backend.deleteCalls, 1);
      expect(monitoringStops, 1);
      expect(local.contacts.all(), isEmpty);
      expect(local.ownerUserId, isNull);
      expect(snapshotFile().existsSync(), isFalse);
    });

    test('deleteAccount failure keeps local data', () async {
      await seedContact();
      backend.deleteError =
          const AuthBackendException(AuthBackendError.offline);

      final result = await auth.deleteAccount();

      expect(result.isFailure, isTrue);
      expect(result.error!.code, ResultErrorCode.authOffline);
      expect(backend.deleteCalls, 1);
      expect(monitoringStops, 0);
      expect(local.contacts.all(), isNotEmpty);
    });

    test('sendPasswordReset maps an offline failure', () async {
      backend.resetError = const AuthBackendException(AuthBackendError.offline);

      final result = await auth.sendPasswordReset('a@example.com');

      expect(result.isFailure, isTrue);
      expect(result.error!.code, ResultErrorCode.authOffline);
      expect(backend.resetCalls, 1);
    });
  });
}
