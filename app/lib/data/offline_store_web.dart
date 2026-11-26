import 'package:web/web.dart' as web;
import 'offline_store.dart';

class _WebStore implements OfflineStore {
  static const _k = 'offline_orders_v1';
  @override
  String? read() { try { return web.window.localStorage.getItem(_k); } catch (_) { return null; } }
  @override
  void write(String value) { try { web.window.localStorage.setItem(_k, value); } catch (_) {} }
}

OfflineStore deviceStore() => _WebStore();
