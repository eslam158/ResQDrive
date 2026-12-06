import 'dart:async';

/// Serializes asynchronous work.
///
/// Every repository sends its writes through one of these so a `get` followed
/// by an `await put` can never interleave with another write (docs/01 §10).
///
/// A failing task is returned to its caller but never breaks the chain: the
/// next task still runs.
class SerialQueue {
  Future<void> _tail = Future<void>.value();

  /// Runs [action] after every previously queued action has finished.
  Future<T> run<T>(FutureOr<T> Function() action) {
    final completer = Completer<T>();

    _tail = _tail.then((_) async {
      try {
        final value = await action();
        completer.complete(value);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }

  /// Completes when every task queued so far has finished.
  Future<void> get idle => _tail;
}
