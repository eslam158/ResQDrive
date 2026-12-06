import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_backend.dart';
import 'auth_user.dart';

/// The only file in the app that imports `supabase_flutter`.
///
/// Keeping this behind [AuthBackend] means tests and the emergency path never
/// need the network or a Supabase project.
class SupabaseAuthBackend implements AuthBackend {
  SupabaseAuthBackend(this._client);

  /// Reads the compile-time values supplied by:
  ///
  /// ```bash
  /// flutter run --dart-define-from-file=env.json
  /// ```
  ///
  /// Initialization only touches local storage (SharedPreferences) and a
  /// cached session; it never performs a required network round-trip. Any
  /// failure is converted to [UnavailableAuthBackend] so the app still starts.
  static Future<AuthBackend> initialize() async {
    const url = String.fromEnvironment('SUPABASE_URL');
    const key = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (url.isEmpty || key.isEmpty) {
      return const UnavailableAuthBackend();
    }

    try {
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        // Never print auth diagnostics: they can contain account identifiers.
        debug: false,
      );
    } catch (_) {
      // A hot restart can report "already initialized"; try the existing
      // instance below. A real failure falls through to unavailable.
    }

    try {
      return SupabaseAuthBackend(Supabase.instance.client);
    } catch (_) {
      return const UnavailableAuthBackend();
    }
  }

  static const Duration _networkTimeout = Duration(seconds: 20);

  final SupabaseClient _client;

  @override
  AppUser? get currentUser {
    final user = _client.auth.currentUser;
    return user == null ? null : _toAppUser(user);
  }

  @override
  Stream<AppUser?> get authChanges async* {
    // A refresh error must not escape as an unhandled stream error.
    final changes = _client.auth.onAuthStateChange.handleError(
      (Object _, StackTrace __) {},
    );
    await for (final state in changes) {
      final user = state.session?.user;
      yield user == null ? null : _toAppUser(user);
    }
  }

  @override
  Future<AppUser> signUp(
    String email,
    String password, {
    String? displayName,
  }) async {
    final response = await _guard(
      () => _client.auth.signUp(
        email: email,
        password: password,
        data: <String, dynamic>{
          if (displayName != null && displayName.trim().isNotEmpty)
            'display_name': displayName.trim(),
        },
      ),
    );

    final user = response.user;
    if (user == null) {
      throw const AuthBackendException(AuthBackendError.unknown);
    }
    // With "Confirm email" ON, no session exists until the user confirms.
    if (response.session == null) {
      throw const AuthBackendException(AuthBackendError.emailNotConfirmed);
    }
    return _toAppUser(user);
  }

  @override
  Future<AppUser> signIn(String email, String password) async {
    final response = await _guard(
      () => _client.auth.signInWithPassword(
        email: email,
        password: password,
      ),
    );
    final user = response.user;
    if (user == null) {
      throw const AuthBackendException(AuthBackendError.invalidCredentials);
    }
    return _toAppUser(user);
  }

  @override
  Future<void> sendPasswordReset(String email) {
    return _guard(() => _client.auth.resetPasswordForEmail(email));
  }

  @override
  Future<void> signOut() async {
    // `SignOutScope.local` removes the persisted session first, so sign-out
    // works offline. The follow-up server call is best effort: do not wrap it
    // in the network timeout, or an offline sign-out would make the UI wait.
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // The local session is already gone; a server/network failure must never
      // keep the user logged in on this phone.
    }
  }

  @override
  Future<void> deleteAccount() async {
    try {
      final response = await _client.functions
          .invoke('delete-account')
          .timeout(_networkTimeout);
      if (response.status < 200 || response.status >= 300) {
        if (response.status == 401) {
          throw const AuthBackendException(AuthBackendError.unauthorized);
        }
        throw const AuthBackendException(AuthBackendError.unknown);
      }
    } on AuthBackendException {
      rethrow;
    } on FunctionException catch (error) {
      if (error.status == 401) {
        throw const AuthBackendException(AuthBackendError.unauthorized);
      }
      if (error.status == 0 || _looksOffline(error)) {
        throw const AuthBackendException(AuthBackendError.offline);
      }
      throw const AuthBackendException(AuthBackendError.unknown);
    } on TimeoutException {
      throw const AuthBackendException(AuthBackendError.offline);
    } on Object catch (error) {
      if (_looksOffline(error)) {
        throw const AuthBackendException(AuthBackendError.offline);
      }
      throw const AuthBackendException(AuthBackendError.unknown);
    }

    // The auth user is gone; drop the now-meaningless local session.
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Local wipe still runs in AuthRepository.
    }
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action().timeout(_networkTimeout);
    } on AuthWeakPasswordException {
      throw const AuthBackendException(AuthBackendError.weakPassword);
    } on AuthRetryableFetchException {
      throw const AuthBackendException(AuthBackendError.offline);
    } on AuthException catch (error) {
      throw _mapAuthException(error);
    } on TimeoutException {
      throw const AuthBackendException(AuthBackendError.offline);
    } on SocketException {
      throw const AuthBackendException(AuthBackendError.offline);
    } on Object catch (error) {
      if (_looksOffline(error)) {
        throw const AuthBackendException(AuthBackendError.offline);
      }
      throw const AuthBackendException(AuthBackendError.unknown);
    }
  }

  static AuthBackendException _mapAuthException(AuthException error) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();

    if (code.contains('weak_password')) {
      return const AuthBackendException(AuthBackendError.weakPassword);
    }
    if (code.contains('email_not_confirmed') ||
        message.contains('email not confirmed')) {
      return const AuthBackendException(AuthBackendError.emailNotConfirmed);
    }
    if (code.contains('user_already_exists') ||
        message.contains('already registered') ||
        message.contains('already exists')) {
      return const AuthBackendException(AuthBackendError.emailInUse);
    }
    if (code.contains('invalid_credentials') ||
        code.contains('invalid_grant') ||
        message.contains('invalid login')) {
      return const AuthBackendException(AuthBackendError.invalidCredentials);
    }
    if (error.statusCode == '401' || error.statusCode == '403') {
      return const AuthBackendException(AuthBackendError.unauthorized);
    }
    if (_looksOffline(error)) {
      return const AuthBackendException(AuthBackendError.offline);
    }
    return const AuthBackendException(AuthBackendError.unknown);
  }

  /// Classifies network errors without ever showing their text to the user.
  static bool _looksOffline(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('failed host lookup') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection closed') ||
        text.contains('connection reset') ||
        text.contains('timed out') ||
        text.contains('timeout') ||
        text.contains('clientexception') ||
        text.contains('xmlhttprequest error');
  }

  static AppUser _toAppUser(User user) {
    final rawName = user.userMetadata?['display_name'];
    final displayName =
        rawName is String && rawName.trim().isNotEmpty ? rawName.trim() : null;
    return AppUser(
      id: user.id,
      email: user.email,
      displayName: displayName,
    );
  }
}
