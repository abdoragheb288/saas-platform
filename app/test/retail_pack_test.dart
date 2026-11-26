import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/screens/retail_pack.dart';
import 'package:platform_app/theme.dart';

void main() {
  test('demo repo: bundle rules (no nesting, no self, no duplicate, empty resets)', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final m = (await r.menu('t1')).where((x) => x['active'] == true).toList();
    final a = m[0]['id'] as String, b = m[1]['id'] as String;
    await r.setBundle(a, [{'item_id': b, 'qty': 2}]);
    expect((await r.bundleComponents('t1')).length, 1);
    expect(() => r.setBundle(a, [{'item_id': a, 'qty': 1}]), throwsA(isA<String>()));
    expect(() => r.setBundle(a, [{'item_id': b, 'qty': 1}, {'item_id': b, 'qty': 1}]), throwsA(isA<String>()));
    expect(() => r.setBundle(b, [{'item_id': a, 'qty': 1}]), throwsA(isA<String>()));
    await r.setBundle(a, []);
    expect(await r.bundleComponents('t1'), isEmpty);
  });

  test('demo repo: exchange refunds the returned share, links a new order, repeat is a no-op, cannot over-return', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    final price = item['price'] as num;
    final o = (await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 2}], 'kx1'))['id'] as String;
    await r.payOrder(o, 'cash');
    final lines = await r.orderLines(o);
    final res = await r.exchangeOrder(o, [{'order_item_id': lines.first['id'], 'qty': 1}], [{'menu_item_id': item['id'], 'qty': 1}], 'cash', false, 'kx2');
    expect(res['refunded'], price);
    expect(res['new_order'], isNotNull);
    final again = await r.exchangeOrder(o, [{'order_item_id': lines.first['id'], 'qty': 1}], [{'menu_item_id': item['id'], 'qty': 1}], 'cash', false, 'kx2');
    expect(again['repeat'], true);
    expect((await r.orderLines(o)).first['returned'], 1);
    expect(() => r.exchangeOrder(o, [{'order_item_id': lines.first['id'], 'qty': 2}], [], 'cash', false, 'kx3'), throwsA(isA<String>()));
  });

  testWidgets('exchange sheet: confirm stays off until something is returned', (tester) async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final lines = [{'id': 'l1', 'name': 'قميص', 'qty': 2, 'unit_price': 100, 'returned': 0}];
    await tester.pumpWidget(MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: Scaffold(body: ExchangeSheet(repo: r, tenantId: 't1', order: const {'id': 'o1', 'number': 1}, lines: lines, menu: const []))));
    FilledButton btn() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'تأكيد التبديل'));
    expect(btn().onPressed, isNull);
    await tester.tap(find.byTooltip('أكتر').first);
    await tester.pump();
    expect(btn().onPressed, isNotNull);
    expect(find.text('المرتجع 100 ج • الجديد 0 ج'), findsOneWidget);
  });
}
