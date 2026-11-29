import 'dart:math';

/// Exponential backoff with jitter.
///
/// Alert retries (docs/01 §9): 10 s, 20 s, 40 s, ... capped at 5 minutes,
/// at most 8 attempts and at most 60 minutes after creation.
/// Sync retries (docs/06 §5): 30 s, 60 s, ... capped at 15 minutes.
class Backoff {
  Backoff({
    this.base = const Duration(seconds: 10),
    this.cap = const Duration(minutes: 5),
    this.jitterRatio = 0.2,
    Random? random,
  })  : assert(jitterRatio >= 0),
        _random = random ?? Random();

  /// Default alert retry policy.
  static final Backoff alerts = Backoff();

  /// Default background-sync retry policy.
  static final Backoff sync = Backoff(
    base: const Duration(seconds: 30),
    cap: const Duration(minutes: 15),
  );

  final Duration base;
  final Duration cap;

  /// Jitter is added on top of the exponential delay and then clamped to
  /// [cap]. `0.2` means up to +20%.
  final double jitterRatio;

  final Random _random;

  /// Delay for a 1-based attempt number.
  ///
  /// Attempt 1 returns ~[base], attempt 2 ~2×[base], and so on, never more
  /// than [cap].
  Duration delayForAttempt(int attempt) {
    final safeAttempt = attempt < 1 ? 1 : attempt;
    // Avoid shifting by huge amounts if a corrupt retryCount is loaded.
    final exponent = min(safeAttempt - 1, 30);
    final exponentialMs = base.inMilliseconds * (1 << exponent);
    final cappedMs = min(exponentialMs, cap.inMilliseconds);
    final jitterMs = (cappedMs * jitterRatio * _random.nextDouble()).round();
    return Duration(milliseconds: min(cappedMs + jitterMs, cap.inMilliseconds));
  }

  /// Convenience for repositories that store `nextRetryAt` as epoch ms.
  int delayMsForAttempt(int attempt) => delayForAttempt(attempt).inMilliseconds;

  /// True when an alert must be abandoned instead of retried again.
  ///
  /// [retryCount] is the number of failed attempts already recorded.
  bool isExhausted(
    int retryCount, {
    required int createdAtMs,
    required int nowMs,
    int maxAttempts = 8,
    Duration maxAge = const Duration(minutes: 60),
  }) {
    if (retryCount >= maxAttempts) return true;
    return nowMs - createdAtMs >= maxAge.inMilliseconds;
  }
}
