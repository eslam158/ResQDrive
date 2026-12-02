import 'auth_user.dart';

/// Low-level auth operations. The only implementation that talks to
/// `supabase_flutter` is `SupabaseAuthBackend`; tests inject a fake.
abstract class AuthBackend {
  /// The locally cached session user. Must work offline.
  AppUser? get currentUser;

  /// Auth-state changes. Implementations must not tear the app down when a
  /// token refresh fails offline.
  Stream<AppUser?> get authChanges;

  /// Online only.
  Future<AppUser> signUp(
    String email,
    String password, {
    String? displayName,
  });

  /// Online only.
  Future<AppUser> signIn(String email, String password);

  /// Online only.
  Future<void> sendPasswordReset(String email);

  /// Best-effort local sign-out; must not require the network to complete.
  Future<void> signOut();

  /// Calls the `delete-account` Edge Function. Online only.
  Future<void> deleteAccount();
}

/// Why an auth backend operation failed. No provider text is exposed.
enum AuthBackendError {
  offline,
  invalidCredentials,
  emailInUse,
  weakPassword,
  emailNotConfirmed,
  unauthorized,
  configuration,
  unknown,
}

class AuthBackendException implements Exception {
  const AuthBackendException(this.kind);

  final AuthBackendError kind;

  @override
  String toString() => 'AuthBackendException(${kind.name})';
}

/// Used when the app was started without `SUPABASE_URL` / `SUPABASE_ANON_KEY`
/// (or `Supabase.initialize` failed). The app still starts; auth actions show a
/// configuration message instead of crashing.
class UnavailableAuthBackend implements AuthBackend {
  const UnavailableAuthBackend();

  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> get authChanges => const Stream<AppUser?>.empty();

  @override
  Future<AppUser> signUp(
    String email,
    String password, {
    String? displayName,
  }) =>
      throw const AuthBackendException(AuthBackendError.configuration);

  @override
  Future<AppUser> signIn(String email, String password) =>
      throw const AuthBackendException(AuthBackendError.configuration);

  @override
  Future<void> sendPasswordReset(String email) =>
      throw const AuthBackendException(AuthBackendError.configuration);

  @override
  Future<void> signOut() async {
    // No local Supabase session exists.
  }

  @override
  Future<void> deleteAccount() =>
      throw const AuthBackendException(AuthBackendError.configuration);
}
