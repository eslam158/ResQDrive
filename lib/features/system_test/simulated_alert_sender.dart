import '../../data/data.dart';

/// The only sender used by the Phase 10 "System Test" flow.
///
/// It never talks to SMS, the network or a platform channel. It claims each
/// alert and immediately marks it `sentToCarrier`, so the accident history and
/// alert summary show what would have happened. The UI labels this as a
/// simulation.
class SimulatedAlertSender {
  SimulatedAlertSender(this.alerts);

  final AlertRepository alerts;

  static const bool isSimulated = true;

  /// Claims and marks every pending alert as sent. Returns how many were
  /// actually claimed (an alert already sent is skipped).
  Future<int> send(List<EmergencyAlert> pending) async {
    var sent = 0;
    for (final alert in pending) {
      if (await alerts.claimForSending(alert.id)) {
        await alerts.markSent(alert.id);
        sent++;
      }
    }
    return sent;
  }
}
