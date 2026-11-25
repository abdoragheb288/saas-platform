import 'package:supabase_flutter/supabase_flutter.dart';

/// Non-web builds (tests, other platforms) keep the session in memory only.
class MemoryTabStorage extends LocalStorage {
  MemoryTabStorage();
  String? _v;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => _v != null;
  @override
  Future<String?> accessToken() async => _v;
  @override
  Future<void> removePersistedSession() async => _v = null;
  @override
  Future<void> persistSession(String s) async => _v = s;
}

LocalStorage create() => MemoryTabStorage();
