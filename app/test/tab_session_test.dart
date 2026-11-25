import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/tab_session_stub.dart';

void main() {
  test('each tab storage is independent and clears on remove', () async {
    final a = MemoryTabStorage(), b = MemoryTabStorage();
    await a.persistSession('{"user":"staff"}');
    expect(await b.hasAccessToken(), isFalse);
    await b.persistSession('{"user":"tenant"}');
    expect(await a.accessToken(), '{"user":"staff"}');
    expect(await b.accessToken(), '{"user":"tenant"}');
    await b.removePersistedSession();
    expect(await b.hasAccessToken(), isFalse);
    expect(await a.hasAccessToken(), isTrue);
  });
}
