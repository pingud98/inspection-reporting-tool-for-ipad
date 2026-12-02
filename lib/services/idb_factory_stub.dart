import 'package:idb_shim/idb_client_memory.dart';

/// Non-web platforms have no persistent store yet. Fail loudly instead of
/// silently keeping reports in memory (they would vanish on restart).
/// Tests use `ReportStore.memory()`; a native iPad build must add a persistent
/// factory here first (e.g. idb_sembast on top of path_provider).
IdbFactory platformIdbFactory() => throw UnsupportedError(
    'No persistent report storage on this platform yet; '
    'add idb_sembast before building natively.');
