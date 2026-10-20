enum SyncEntityType {
  attempt,
  session,
  sessionQuestion,
  questionState,
  note,
  highlight,
  setting,
}

class SyncEvent {
  const SyncEvent({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.logicalClock,
    required this.payload,
    required this.createdAt,
  });

  final String id;
  final SyncEntityType entityType;
  final String entityId;
  final String operation;
  final int logicalClock;
  final Map<String, Object?> payload;
  final DateTime createdAt;
}

abstract interface class SyncTransport {
  Future<void> push(List<SyncEvent> events);

  Future<List<SyncEvent>> pull({required String? cursor});
}

/// Default transport: local study features remain available and no network is
/// contacted.
class DisabledSyncTransport implements SyncTransport {
  const DisabledSyncTransport();

  @override
  Future<List<SyncEvent>> pull({required String? cursor}) async => const [];

  @override
  Future<void> push(List<SyncEvent> events) async {}
}
