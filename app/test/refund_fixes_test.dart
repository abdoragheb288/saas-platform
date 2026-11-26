import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/demo_repo.dart';

void main() {
  test('demo repo: exchange restock reverses its cost share, full refund restocks only the rest and reverses the rest', () async {
    final r = DemoRepo();
    Future<num> stock(String id) async => (await r.materials('t1')).firstWhere((m) => m['id'] == id)['stock'] as num;
    final s0 = [await stock('r1'), await stock('r2')];
    final o = (await r.createOrder('t1', null, null, [{'menu_item_id': 'm1', 'qty': 4}], 'rf-1'))['id'] as String;
    await r.setOrderStatus(o, 'preparing');
    await r.payOrder(o, 'cash');
    final unit = 18 * 0.6 + 200 * 0.04;
    var rep = await r.dailyReport('t1', null);
    expect(rep['cost'] as num, closeTo(4 * unit, 1e-9));
    final lines = await r.orderLines(o);
    final price = lines.first['unit_price'] as num;
    await r.exchangeOrder(o, [{'order_item_id': lines.first['id'], 'qty': 2}], [], 'cash', true, 'rf-2');
    expect(await stock('r1'), s0[0] - 4 * 18 + 2 * 18);
    rep = await r.dailyReport('t1', null);
    expect(rep['cost'] as num, closeTo(2 * unit, 1e-9));
    expect(rep['costed_revenue'] as num, closeTo(2 * price, 1e-9));
    await r.refundOrder(o, 2 * price, 'cash', 'x', true);
    expect(await stock('r1'), s0[0]);
    expect(await stock('r2'), s0[1]);
    rep = await r.dailyReport('t1', null);
    expect(rep['cost'] as num, closeTo(0, 1e-9));
    expect(rep['costed_revenue'] as num, closeTo(0, 1e-9));
  });
}
