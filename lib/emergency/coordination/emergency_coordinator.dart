import 'emergency_channel.dart';
import 'emergency_operation.dart';
import 'emergency_policy.dart';

class EmergencyDispatchRequest {
  const EmergencyDispatchRequest({
    required this.incidentId,
    required this.recipientIds,
    required this.context,
  });

  final String incidentId;
  final List<String> recipientIds;
  final EmergencyChannelContext context;
}

class EmergencyDispatchResult {
  const EmergencyDispatchResult({required this.operations});
  final List<EmergencyOperationRecord> operations;
}

typedef OperationIdFactory = String Function({
  required String incidentId,
  required String recipientId,
  required EmergencyChannelKind channel,
});

typedef NowMs = int Function();

/// Minimal dynamic coordinator skeleton.
///
/// - Evaluates capabilities per channel.
/// - Executes independent eligible channels concurrently.
/// - Never blocks one channel on another.
/// - Returns honest per-operation statuses (no fake delivery).
/// Persistence/retry wiring is handled by callers/existing repositories.
class EmergencyCoordinator {
  EmergencyCoordinator({
    required List<EmergencyChannel> channels,
    EmergencyPolicy policy = const EmergencyPolicy(),
    OperationIdFactory? operationIdFactory,
    NowMs? nowMs,
  })  : _channels = List.unmodifiable(channels),
        _policy = policy,
        _operationIdFactory = operationIdFactory ?? _defaultOpId,
        _nowMs = nowMs ?? _defaultNow;

  final List<EmergencyChannel> _channels;
  final EmergencyPolicy _policy;
  final OperationIdFactory _operationIdFactory;
  final NowMs _nowMs;

  EmergencyPolicy get policy => _policy;

  static String _defaultOpId({
    required String incidentId,
    required String recipientId,
    required EmergencyChannelKind channel,
  }) {
    return '$incidentId:${channel.name}:$recipientId';
  }

  static int _defaultNow() => DateTime.now().millisecondsSinceEpoch;

  Future<EmergencyDispatchResult> dispatch(
      EmergencyDispatchRequest request) async {
    final evaluations = await Future.wait(_channels.map((c) async {
      try {
        final cap = await c.evaluate(request.context);
        return _EvalResult(channel: c, capability: cap);
      } catch (_) {
        return _EvalResult(
          channel: c,
          capability: ChannelCapability(
            channel: c.kind,
            available: false,
            requiresUserAction: false,
            blockedReason: 'evaluation_error',
          ),
        );
      }
    }));

    final futures = <Future<EmergencyOperationRecord>>[];
    for (final entry in evaluations) {
      final channel = entry.channel;
      final cap = entry.capability;
      for (final recipientId in request.recipientIds) {
        futures.add(Future(() async {
          final now = _nowMs();
          final base = EmergencyOperationRecord(
            operationId: _operationIdFactory(
              incidentId: request.incidentId,
              recipientId: recipientId,
              channel: channel.kind,
            ),
            incidentId: request.incidentId,
            recipientId: recipientId,
            channel: channel.kind,
            status: EmergencyOperationStatus.notStarted,
            attemptCount: 0,
            createdAtMs: now,
            updatedAtMs: now,
            idempotencyKey:
                '${request.incidentId}:${channel.kind.name}:$recipientId',
          );

          try {
            if (!cap.available) {
              return base.copyWith(
                status: _blockedStatusFor(cap),
                updatedAtMs: _nowMs(),
                lastErrorCategory: cap.blockedReason ?? 'unavailable',
                lastErrorMessage: cap.blockedReason,
              );
            }

            if (cap.requiresUserAction) {
              return base.copyWith(
                status: EmergencyOperationStatus.requiresUserAction,
                updatedAtMs: _nowMs(),
                lastErrorCategory: cap.blockedReason,
                lastErrorMessage: cap.blockedReason,
              );
            }

            // Actual send execution is adapter-specific; this skeleton only
            // classifies eligibility. Callers execute real adapters.
            return base.copyWith(
              status: EmergencyOperationStatus.pending,
              updatedAtMs: _nowMs(),
            );
          } catch (_) {
            return base.copyWith(
              status: EmergencyOperationStatus.failed,
              updatedAtMs: _nowMs(),
              lastErrorCategory: 'internal_error',
              lastErrorMessage: 'operation_build_failed',
            );
          }
        }));
      }
    }

    final operations = await Future.wait(futures);
    return EmergencyDispatchResult(operations: List.unmodifiable(operations));
  }

  EmergencyOperationStatus _blockedStatusFor(ChannelCapability cap) {
    final reason = (cap.blockedReason ?? '').toLowerCase();
    if (reason.contains('permission')) {
      return EmergencyOperationStatus.blockedByPermission;
    }
    if (reason.contains('policy') || reason.contains('consent')) {
      return EmergencyOperationStatus.blockedByPolicy;
    }
    return EmergencyOperationStatus.unavailable;
  }
}

class _EvalResult {
  const _EvalResult({required this.channel, required this.capability});
  final EmergencyChannel channel;
  final ChannelCapability capability;
}
