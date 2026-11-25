import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

const _key = 'platform.tab.session';

/// Keeps the session in this tab's sessionStorage: survives reload, never shared with other tabs.
class SessionStorageTabStorage extends LocalStorage {
  const SessionStorageTabStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => web.window.sessionStorage.getItem(_key) != null;
  @override
  Future<String?> accessToken() async => web.window.sessionStorage.getItem(_key);
  @override
  Future<void> removePersistedSession() async => web.window.sessionStorage.removeItem(_key);
  @override
  Future<void> persistSession(String s) async => web.window.sessionStorage.setItem(_key, s);
}

LocalStorage create() => const SessionStorageTabStorage();
