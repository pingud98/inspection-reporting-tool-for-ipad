import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Asks the browser to keep this site's data (IndexedDB) even under storage
/// pressure, and reports whether it is now persistent. Safari grants this to
/// web apps added to the Home Screen; in a normal tab it may refuse, in which
/// case the app shows a warning.
Future<bool> ensurePersistentStorage() async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return (await storage.persist().toDart).toDart;
  } catch (_) {
    return false; // API unavailable (older browsers)
  }
}
