import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/data/repo.dart';

void main() {
  test('presets only use known permission keys', () {
    for (final p in memberPresets.values) {
      expect(p.every(memberPerms.containsKey), isTrue);
    }
    expect(memberPresets['ويتر'], ['sell']);
  });

  test('demo: invite, list, remove, bad email', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    expect(await r.addMember('t', 'Cash@Example.com', ['sell'], 'Kareem'), 'invited');
    var d = await r.membersList('t');
    expect((d['invites'] as List).single['email'], 'cash@example.com');
    expect((d['members'] as List).first['role'], 'owner');
    await r.removeInvite('t', (d['invites'] as List).single['id'] as String);
    d = await r.membersList('t');
    expect(d['invites'], isEmpty);
    expect(() => r.addMember('t', 'nope', [], ''), throwsException);
  });
}
