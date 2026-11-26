import 'dart:convert';
import '../data/offline_store.dart';
import '../data/repo.dart';

/// Orders taken while the network was down, kept on the device until they can be sent.
/// Each entry keeps the key the order was created with, so sending twice never makes two orders.
class OfflineQueue {
  OfflineQueue(this.store);
  final OfflineStore store;

  List<Map<String, dynamic>> all() {
    final raw = store.read();
    if (raw == null || raw.isEmpty) return [];
    try {
      return [for (final e in jsonDecode(raw) as List) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  List<Map<String, dynamic>> forTenant(String tenantId) => [for (final e in all()) if (e['tenant'] == tenantId) e];

  void add(String tenantId, String key, String? table, String? note, List<Map<String, dynamic>> lines) {
    final l = all();
    if (l.any((e) => e['key'] == key)) return;
    l.add({'tenant': tenantId, 'key': key, 'table': table, 'note': note, 'lines': lines, 'taken_at': DateTime.now().toUtc().toIso8601String()});
    store.write(jsonEncode(l));
  }

  void _remove(String key) => store.write(jsonEncode([for (final e in all()) if (e['key'] != key) e]));

  /// Sends every waiting order of this shop, oldest first. An entry is removed only after the server confirms it.
  /// Stops at the first network failure. A refused order (menu item gone, for example) stays in the queue and is
  /// counted in [failed] so someone can look at it. Returns {sent, failed, shortfalls}.
  Future<Map<String, int>> flush(Repo repo, String tenantId) async {
    var sent = 0, failed = 0, short = 0;
    for (final e in forTenant(tenantId)) {
      try {
        final r = await repo.replayOffline(tenantId, e['table'] as String?, e['note'] as String?, (e['lines'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList(), e['key'] as String, DateTime.parse(e['taken_at'] as String));
        _remove(e['key'] as String);
        sent++;
        short += (r['shortfalls'] as num?)?.toInt() ?? 0;
      } catch (err) {
        if (err == kNetworkDown) break;
        failed++;
      }
    }
    return {'sent': sent, 'failed': failed, 'shortfalls': short};
  }
}
