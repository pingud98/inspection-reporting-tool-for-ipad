/// Whether stored reports are protected from automatic eviction.
/// Non-web platforms: app storage is not evicted, so always true.
Future<bool> ensurePersistentStorage() async => true;
