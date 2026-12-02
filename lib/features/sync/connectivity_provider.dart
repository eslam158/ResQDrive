import 'package:connectivity_plus/connectivity_plus.dart';

/// Converts `connectivity_plus` events into a simple online/offline stream.
///
/// It is kept out of `SyncService` (which takes a plain `Stream<bool>`) so the
/// sync tests stay plugin-free.
class ConnectivityProvider {
  ConnectivityProvider._();

  static Stream<bool> watch() async* {
    final connectivity = Connectivity();

    try {
      yield _isOnline(await connectivity.checkConnectivity());
    } catch (_) {
      // If the platform cannot report connectivity, assume online and let the
      // actual network call decide.
      yield true;
    }

    yield* connectivity.onConnectivityChanged
        .map(_isOnline)
        .handleError((Object _) {});
  }

  static bool _isOnline(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
