import 'dart:async';

import '../../data/repositories/local_data.dart';
import '../../data/util/result.dart';
import 'auth_backend.dart';
import 'auth_user.dart';

/// App-level auth service (docs/04 §8).
///
/// Owns the local-data side of sign-in/sign-out, while [AuthBackend] hides
/// Supabase. `currentUser` comes from the cached backend session, so it works
/// offline. A failed token refresh is never allowed to clear the user.
class AuthRepository {
  AuthRepository({
    required AuthBackend backend,
    required LocalData localData,
    Future<void> Function()? onMonitoringStop,
    Future<void> Function()? finalPush,
  })  : _backend = backend,
        _localData = localData,
        _onMonitoringStop = onMonitoringStop,
        _finalPush = finalPush,
        _lastKnownUser = backend.currentUser {
    _backendSub = backend.authChanges
        .handleError(
          (Object _, StackTrace __) {},
        )
        .listen(_onBackendUser);
  }

  final AuthBackend _backend;
  final LocalData _localData;

  /// Called after a successful sign-out/delete to ask the monitoring layer to
  /// stop. No native code is invoked here (Phase 6 scope).
  final Future<void> Function()? _onMonitoringStop;

  /// PHASE 7 HOOK: the only place SyncService may attempt a final push before
  /// local data is wiped. It does not exist yet, so this stays null and
  /// sign-out proceeds without blocking.
  final Future<void> Function()? _finalPush;

  final StreamController<AppUser?> _changes =
      StreamController<AppUser?>.broadcast();

  late final StreamSubscription<AppUser?> _backendSub;

  AppUser? _lastKnownUser;

  /// True only after this app explicitly signed out or deleted the account.
  /// A spurious `signedOut` caused by an offline refresh failure is ignored.
  bool _explicitSignOut = false;

  /// The locally cached session user. Works offline.
  AppUser? get currentUser {
    if (_explicitSignOut) return null;
    return _backend.currentUser ?? _lastKnownUser;
  }

  /// Emits the current user first, then every change. Safe to listen multiple
  /// times (the gate has one listener).
  Stream<AppUser?> authChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  /// Online only. Signs the new account in and remembers it locally.
  Future<Result<AppUser>> signUp(
    String email,
    String password, {
    String? displayName,
  }) async {
    try {
      final user = await _backend.signUp(
        email.trim(),
        password,
        displayName: displayName,
      );
      await _adoptUser(user);
      return Result<AppUser>.success(user);
    } on AuthBackendException catch (error) {
      return Result<AppUser>.failure(_errorFor(error.kind));
    } on Object {
      return Result<AppUser>.failure(_errorFor(AuthBackendError.unknown));
    }
  }

  /// Online only.
  Future<Result<AppUser>> signIn(String email, String password) async {
    try {
      final user = await _backend.signIn(email.trim(), password);
      await _adoptUser(user);
      return Result<AppUser>.success(user);
    } on AuthBackendException catch (error) {
      return Result<AppUser>.failure(_errorFor(error.kind));
    } on Object {
      return Result<AppUser>.failure(_errorFor(AuthBackendError.unknown));
    }
  }

  /// Online only.
  Future<Result<void>> sendPasswordReset(String email) async {
    try {
      await _backend.sendPasswordReset(email.trim());
      return Result<void>.ok();
    } on AuthBackendException catch (error) {
      return Result<void>.failure(_errorFor(error.kind));
    } on Object {
      return Result<void>.failure(_errorFor(AuthBackendError.unknown));
    }
  }

  /// Warns about unsynced local data unless [discardUnsynced] is true.
  ///
  /// The UI shows the warning and asks the user; that is where "offline and
  /// data may be lost" is explained. Sign-out itself always works offline.
  Future<Result<void>> signOut({
    bool wipeLocalData = true,
    bool discardUnsynced = false,
  }) async {
    if (wipeLocalData && !discardUnsynced && _localData.hasUnsyncedLocalData) {
      return Result<void>.failure(
        const ResultError(
          ResultErrorCode.authUnsyncedData,
          'Some local data has not been synced yet and may be lost.',
        ),
      );
    }

    // PHASE 7 HOOK: attempt one final push if SyncService exists. A failure or
    // offline state must not block sign-out.
    final finalPush = _finalPush;
    if (finalPush != null) {
      try {
        await finalPush();
      } catch (_) {
        // Best effort only.
      }
    }

    // Monitoring must stop before the local data it depends on is wiped
    // (docs/06 §7). Failure is best effort and never blocks sign-out.
    await _stopMonitoring();

    _explicitSignOut = true;
    _lastKnownUser = null;
    _changes.add(null);

    try {
      await _backend.signOut();
    } catch (_) {
      // Local sign-out is authoritative for this phone; never keep the UI
      // logged in because the network failed.
    }

    if (wipeLocalData) {
      await _safeWipe();
    }
    return Result<void>.ok();
  }

  /// Deletes the cloud auth user via the Edge Function, then wipes this phone.
  /// Online only.
  Future<Result<void>> deleteAccount() async {
    try {
      await _backend.deleteAccount();
    } on AuthBackendException catch (error) {
      return Result<void>.failure(_errorFor(error.kind));
    } on Object {
      return Result<void>.failure(_errorFor(AuthBackendError.unknown));
    }

    _explicitSignOut = true;
    _lastKnownUser = null;
    _changes.add(null);

    // The account is already gone in the cloud; local cleanup is best effort
    // so the UI does not report a false "delete failed".
    await _safeWipe();
    await _stopMonitoring();
    return Result<void>.ok();
  }

  Future<void> _adoptUser(AppUser user) async {
    final previousOwner = _localData.ownerUserId;
    if (previousOwner != null && previousOwner != user.id) {
      // Different user on this phone: never mix their data.
      await _localData.wipeUserData();
    }
    await _localData.setOwnerUserId(user.id);
    _lastKnownUser = user;
    _explicitSignOut = false;
    _changes.add(user);
  }

  void _onBackendUser(AppUser? user) {
    if (user == null && !_explicitSignOut) {
      // Offline token refresh failed, or the provider emitted a transient
      // signed-out event. Keep the locally stored session alive.
      if (_lastKnownUser != null) return;
    }
    if (user != null) {
      _lastKnownUser = user;
    }
    _changes.add(currentUser);
  }

  Future<void> _safeWipe() async {
    try {
      await _localData.wipeUserData();
    } catch (_) {
      // A cleanup failure must not re-authenticate the user or crash the app.
    }
  }

  Future<void> _stopMonitoring() async {
    final stop = _onMonitoringStop;
    if (stop == null) return;
    try {
      await stop();
    } catch (_) {
      // Monitoring stop is a request; never break sign-out because of it.
    }
  }

  static ResultError _errorFor(AuthBackendError kind) {
    switch (kind) {
      case AuthBackendError.offline:
        return const ResultError(
          ResultErrorCode.authOffline,
          'Internet is required. Connect and try again.',
        );
      case AuthBackendError.invalidCredentials:
        return const ResultError(
          ResultErrorCode.authInvalidCredentials,
          'The email or password is incorrect.',
        );
      case AuthBackendError.emailInUse:
        return const ResultError(
          ResultErrorCode.authEmailInUse,
          'An account with this email already exists.',
        );
      case AuthBackendError.weakPassword:
        return const ResultError(
          ResultErrorCode.authWeakPassword,
          'Choose a stronger password (at least 6 characters).',
        );
      case AuthBackendError.emailNotConfirmed:
        return const ResultError(
          ResultErrorCode.authEmailNotConfirmed,
          'Check your email to confirm the account, then log in.',
        );
      case AuthBackendError.unauthorized:
        return const ResultError(
          ResultErrorCode.authUnauthorized,
          'Your session is no longer valid. Please log in again.',
        );
      case AuthBackendError.configuration:
        return const ResultError(
          ResultErrorCode.authConfiguration,
          'Cloud sign-in is not configured. Add env.json and restart the app.',
        );
      case AuthBackendError.unknown:
        return const ResultError(
          ResultErrorCode.authUnknown,
          'Something went wrong. Please try again.',
        );
    }
  }

  Future<void> dispose() async {
    await _backendSub.cancel();
    await _changes.close();
  }
}
