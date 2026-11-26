import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/demo_repo.dart';

void main() {
  test('demo repo: PIN format, wrong pin, lockout after 5 misses, single-use approval tied to one order', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    final o = (await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'kp1'))['id'] as String;
    expect(await r.listApprovers(t), isEmpty);
    expect(() => r.setMyPin(t, '12'), throwsA(isA<String>()));
    await r.setMyPin(t, '4821');
    final who = (await r.listApprovers(t)).first['user_id'] as String;
    expect((await r.requestApproval(o, 'discount', who, '0000'))['reason'], 'wrong_pin');
    for (var i = 0; i < 3; i++) { await r.requestApproval(o, 'discount', who, '0000'); }
    expect((await r.requestApproval(o, 'discount', who, '0000'))['reason'], 'locked');
    expect((await r.requestApproval(o, 'discount', who, '4821'))['reason'], 'locked');
  });

  test('demo repo: approved discount goes above the cap once, only for its order and action', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    final o = (await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'kp3'))['id'] as String;
    final o2 = (await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'kp4'))['id'] as String;
    await r.setMyPin(t, '4821');
    final who = (await r.listApprovers(t)).first['user_id'] as String;
    expect(() => r.applyDiscount(o, 'percent', 50, 'x'), throwsA(isA<String>()));
    final ap = (await r.requestApproval(o, 'discount', who, '4821'))['approval'] as String;
    expect(() => r.applyDiscountApproved(o2, 'percent', 50, 'x', ap), throwsA(isA<String>()));
    final res = await r.applyDiscountApproved(o, 'percent', 50, 'تعويض', ap);
    expect(res['discount'], (item['price'] as num) / 2);
    expect(() => r.applyDiscountApproved(o, 'percent', 50, 'x', ap), throwsA(isA<String>()));
    final rap = (await r.requestApproval(o, 'refund', who, '4821'))['approval'] as String;
    expect(() => r.applyDiscountApproved(o2, 'percent', 50, 'x', rap), throwsA(isA<String>()));
  });
}
