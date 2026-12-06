/// Machine-readable failure reasons for repository validation.
///
/// Messages are safe to show to the user and never contain phone numbers or
/// coordinates (docs/01 §15).
enum ResultErrorCode {
  invalidName,
  invalidPhone,
  duplicatePhone,
  maxActiveContacts,
  notFound,
  invalidState,
  invalidInput,

  // Cloud auth (Phase 6). Messages stay generic and never include tokens,
  // e-mail addresses, phone numbers or coordinates.
  authOffline,
  authInvalidCredentials,
  authEmailInUse,
  authWeakPassword,
  authEmailNotConfirmed,
  authUnauthorized,
  authConfiguration,
  authUnsyncedData,
  authUnknown,
}

/// A validation failure returned by a repository.
class ResultError {
  const ResultError(this.code, this.message);

  final ResultErrorCode code;
  final String message;

  @override
  String toString() => '${code.name}: $message';
}

/// A small success/failure value used by repository validation methods.
///
/// Repositories never throw for user input errors; they return a failure so the
/// UI can show a localized message. Programming errors (for example an unknown
/// id passed to a write) still throw.
class Result<T> {
  const Result._(this._value, this.error);

  factory Result.success(T value) => Result<T>._(value, null);

  /// Success for `Result<void>`.
  factory Result.ok() => Result<T>._(null, null);

  factory Result.failure(ResultError error) => Result<T>._(null, error);

  final Object? _value;
  final ResultError? error;

  bool get isSuccess => error == null;

  bool get isFailure => error != null;

  /// The success value. Throws when this is a failure.
  T get value {
    if (error != null) {
      throw StateError('Result is a failure: $error');
    }
    return _value as T;
  }
}
