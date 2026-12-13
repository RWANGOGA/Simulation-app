/// Key-value store that lives only as long as the browser tab.
///
/// Off the web there is no tab, so this is a plain in-memory map. It exists so
/// the same code (and the unit tests) can run on the VM; on mobile the tokens
/// stay in the platform keystore and this is never used.
abstract class BrowserSessionStore {
  String? read(String key);
  void write(String key, String value);
  void delete(String key);
}

class MemorySessionStore implements BrowserSessionStore {
  final Map<String, String> _values = {};

  @override
  String? read(String key) => _values[key];

  @override
  void write(String key, String value) => _values[key] = value;

  @override
  void delete(String key) => _values.remove(key);
}

BrowserSessionStore createBrowserSessionStore() => MemorySessionStore();
