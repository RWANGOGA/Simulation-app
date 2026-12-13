import 'package:web/web.dart' as web;

import 'browser_session_store_stub.dart' show BrowserSessionStore, MemorySessionStore;

export 'browser_session_store_stub.dart' show BrowserSessionStore, MemorySessionStore;

/// `sessionStorage`: survives a reload, is gone when the tab or window closes,
/// and is not shared with other tabs. `localStorage`, which
/// `flutter_secure_storage` uses on web, survives all of those.
class _SessionStorage implements BrowserSessionStore {
  @override
  String? read(String key) {
    try {
      return web.window.sessionStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  @override
  void write(String key, String value) =>
      web.window.sessionStorage.setItem(key, value);

  @override
  void delete(String key) {
    try {
      web.window.sessionStorage.removeItem(key);
    } catch (_) {}
  }
}

BrowserSessionStore createBrowserSessionStore() {
  try {
    // Throws when storage is blocked; fall back to memory, which is stricter
    // still (the sign-in then ends on reload instead of persisting).
    return web.window.sessionStorage.length >= 0
        ? _SessionStorage()
        : MemorySessionStore();
  } catch (_) {
    return MemorySessionStore();
  }
}
