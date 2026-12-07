class EmergencyPolicy {
  const EmergencyPolicy({
    this.maxRetries = 3,
    this.initialBackoffMs = 5000,
    this.maxBackoffMs = 300000,
    this.ambulanceNumber = '123',
  });

  final int maxRetries;
  final int initialBackoffMs;
  final int maxBackoffMs;

  /// Egypt ambulance default; configurable, do not invent other country numbers.
  final String ambulanceNumber;

  int nextBackoffMs(int attempt) {
    if (attempt <= 0) return initialBackoffMs;
    final factor = 1 << (attempt - 1);
    final value = initialBackoffMs * factor;
    return value > maxBackoffMs ? maxBackoffMs : value;
  }
}
