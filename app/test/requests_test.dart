import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/demo_repo.dart';

void main() {
  test('one pending upgrade request per business, decision is final', () async {
    final r = DemoRepo();
    await r.requestUpgrade('t1', 'pro', '01000000000', '');
    expect(() => r.requestUpgrade('t1', 'pro', '01000000000', ''), throwsException);
    final id = (await r.myRequests('t1')).first['id'] as String;
    await r.decideRequest(id, true, 'ok');
    expect((await r.myRequests('t1')).first['status'], 'approved');
    expect(() => r.decideRequest(id, false, ''), throwsException);
  });
  test('onboarding saves profile', () async {
    final r = DemoRepo();
    await r.saveOnboarding('t1', 'القاهرة', '0100', 2, '', ['أ', 'ب']);
    expect((await r.tenantProfile('t1'))!['branches_count'], 2);
  });
}
