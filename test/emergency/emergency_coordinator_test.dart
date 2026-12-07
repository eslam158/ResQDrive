import 'package:flutter_test/flutter_test.dart';
import 'package:risk_drive/emergency/coordination/emergency_channel.dart';
import 'package:risk_drive/emergency/coordination/emergency_coordinator.dart';
import 'package:risk_drive/emergency/coordination/emergency_operation.dart';

class _FakeChannel implements EmergencyChannel {
  _FakeChannel(this.kind, this.capability);
  @override
  final EmergencyChannelKind kind;
  final ChannelCapability capability;
  @override
  Future<ChannelCapability> evaluate(EmergencyChannelContext context) async =>
      capability;
}

class _SlowFailingChannel implements EmergencyChannel {
  _SlowFailingChannel(this.kind);
  @override
  final EmergencyChannelKind kind;
  @override
  Future<ChannelCapability> evaluate(EmergencyChannelContext context) async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    throw StateError('boom');
  }
}

void main() {
  test('dispatch evaluates channels independently and never hard-codes order',
      () async {
    final coordinator = EmergencyCoordinator(channels: [
      _FakeChannel(
          EmergencyChannelKind.sms,
          const ChannelCapability(
              channel: EmergencyChannelKind.sms,
              available: true,
              requiresUserAction: true,
              blockedReason: 'composer')),
      _FakeChannel(
          EmergencyChannelKind.whatsapp,
          const ChannelCapability(
              channel: EmergencyChannelKind.whatsapp,
              available: false,
              requiresUserAction: false,
              blockedReason: 'no_internet')),
      _FakeChannel(
          EmergencyChannelKind.emergencyCall,
          const ChannelCapability(
              channel: EmergencyChannelKind.emergencyCall,
              available: true,
              requiresUserAction: true,
              blockedReason: 'user_confirmation_required')),
    ], nowMs: () => 1000);

    final result = await coordinator.dispatch(const EmergencyDispatchRequest(
      incidentId: 'inc1',
      recipientIds: ['r1'],
      context: EmergencyChannelContext(
        incidentId: 'inc1',
        hasInternet: false,
        hasSmsCapability: true,
        smsPolicyEligible: false,
        whatsappBackendConfigured: false,
        canOpenDialer: true,
      ),
    ));

    expect(result.operations, hasLength(3));
    final byChannel = {for (final op in result.operations) op.channel: op};
    expect(byChannel[EmergencyChannelKind.sms]!.status,
        EmergencyOperationStatus.requiresUserAction);
    expect(byChannel[EmergencyChannelKind.whatsapp]!.status,
        EmergencyOperationStatus.unavailable);
    expect(byChannel[EmergencyChannelKind.emergencyCall]!.status,
        EmergencyOperationStatus.requiresUserAction);
  });

  test('one channel evaluation failure does not block other channels',
      () async {
    final coordinator = EmergencyCoordinator(channels: [
      _SlowFailingChannel(EmergencyChannelKind.whatsapp),
      _FakeChannel(
        EmergencyChannelKind.sms,
        const ChannelCapability(
          channel: EmergencyChannelKind.sms,
          available: true,
          requiresUserAction: true,
          blockedReason: 'composer',
        ),
      ),
    ], nowMs: () => 2000);

    final result = await coordinator.dispatch(const EmergencyDispatchRequest(
      incidentId: 'inc2',
      recipientIds: ['r1'],
      context: EmergencyChannelContext(
        incidentId: 'inc2',
        hasInternet: false,
        hasSmsCapability: true,
        smsPolicyEligible: false,
        whatsappBackendConfigured: false,
        canOpenDialer: true,
      ),
    ));

    final byChannel = {for (final op in result.operations) op.channel: op};
    expect(byChannel[EmergencyChannelKind.whatsapp]!.status,
        EmergencyOperationStatus.unavailable);
    expect(byChannel[EmergencyChannelKind.whatsapp]!.lastErrorCategory,
        'evaluation_error');
    expect(byChannel[EmergencyChannelKind.sms]!.status,
        EmergencyOperationStatus.requiresUserAction);
  });
}
