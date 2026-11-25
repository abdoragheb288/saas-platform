import 'package:supabase_flutter/supabase_flutter.dart';
import 'tab_session_stub.dart' if (dart.library.js_interop) 'tab_session_web.dart' as impl;

/// Session storage that is private to one browser tab.
/// Owner console and a tenant account can then be open in two tabs at once without one overwriting the other.
/// Trade-off: closing the tab signs that tab out; reload keeps it.
LocalStorage tabSessionStorage() => impl.create();
