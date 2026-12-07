import 'emergency_operation.dart';

class ChannelCapability {
  const ChannelCapability({
    required this.channel,
    required this.available,
    required this.requiresUserAction,
    this.blockedReason,
  });

  final EmergencyChannelKind channel;
  final bool available;
  final bool requiresUserAction;
  final String? blockedReason;
}

class EmergencyChannelContext {
  const EmergencyChannelContext({
    required this.incidentId,
    required this.hasInternet,
    required this.hasSmsCapability,
    required this.smsPolicyEligible,
    required this.whatsappBackendConfigured,
    required this.canOpenDialer,
  });

  final String incidentId;
  final bool hasInternet;
  final bool hasSmsCapability;
  final bool smsPolicyEligible;
  final bool whatsappBackendConfigured;
  final bool canOpenDialer;
}

abstract interface class EmergencyChannel {
  EmergencyChannelKind get kind;
  Future<ChannelCapability> evaluate(EmergencyChannelContext context);
}
