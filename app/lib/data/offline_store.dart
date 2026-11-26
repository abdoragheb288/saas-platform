import 'offline_store_stub.dart' if (dart.library.js_interop) 'offline_store_web.dart' as impl;

/// Where the offline queue keeps its text. The browser build uses localStorage; tests use memory.
abstract class OfflineStore {
  String? read();
  void write(String value);
  static OfflineStore device() => impl.deviceStore();
}

class MemoryOfflineStore implements OfflineStore {
  String? _v;
  @override
  String? read() => _v;
  @override
  void write(String value) => _v = value;
}
