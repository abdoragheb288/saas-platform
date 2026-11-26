import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/logic/receipt.dart';
import 'package:platform_app/screens/order_flow.dart';
import 'package:platform_app/screens/tips.dart';
import 'package:platform_app/theme.dart';

void main() {
  test('kitchen ticket: no prices, add-ons in the name, note kept', () {
    final t = kitchenTicketText({
      'number': 7, 'table_label': 'T5', 'created_at': '2026-11-26T14:05:00Z', 'note': 'من غير سكر',
      'order_items': [{'name': 'latte + شوت', 'qty': 2, 'unit_price': 50}],
    });
    expect(t.contains('طاولة T5'), true);
    expect(t.contains('2 × latte + شوت'), true);
    expect(t.contains('ملاحظة: من غير سكر'), true);
    expect(t.contains('ج'), false);
  });

  test('demo repo: pay_table settles only that table, tips once per paid order and stay apart', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    Future<String> mk(String tb) async => (await r.createOrder(t, tb, null, [{'menu_item_id': item['id'], 'qty': 1}], 'k$tb${DateTime.now().microsecondsSinceEpoch}'))['id'] as String;
    final a = await mk('T5'), b = await mk('T5'), c = await mk('T6');
    final res = await r.payTable(t, 'T5', 'cash');
    expect(res['orders'], 2);
    expect(res['paid'], (item['price'] as num) * 2);
    final open = await r.openOrders(t);
    expect(open.firstWhere((o) => o['id'] == c)['paid_at'], isNull);
    expect(() => r.payTable(t, 'T5', 'cash'), throwsA(isA<String>()));
    await r.recordTip(a, 'cash', 12.5);
    await r.recordTip(a, 'cash', 12.5);
    expect(() => r.recordTip(a, 'card', 3), throwsA(isA<String>()));
    expect(() => r.recordTip(c, 'cash', 3), throwsA(isA<String>()));
    await r.recordTip(b, 'card', 7);
    final rep = await r.tipReport(t);
    expect([rep['total'], rep['cash'], rep['card'], rep['count']], [19.5, 12.5, 7, 2]);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('cashier pays a whole table at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      await r.createOrder('t1', 'T5', null, [{'menu_item_id': item['id'], 'qty': 1}], 'ka');
      await r.createOrder('t1', 'T5', null, [{'menu_item_id': item['id'], 'qty': 2}], 'kb');
      var changed = 0;
      Future<void> pump() async {
        final orders = await r.openOrders('t1');
        await t.pumpWidget(MaterialApp(
          theme: Ds.theme(),
          builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!),
          home: Scaffold(body: CashierTab(repo: r, tenantId: 't1', orders: orders, onChanged: () => changed++)),
        ));
        await t.pumpAndSettle();
      }
      await pump();
      expect(find.text('حساب طاولة T5'), findsOneWidget);
      await t.tap(find.text('دفع الطاولة نقدًا'));
      await t.pumpAndSettle();
      expect(find.textContaining('تسجيل تحصيل'), findsOneWidget);
      await t.tap(find.text('تم استلام حساب الطاولة'));
      await t.pumpAndSettle(const Duration(seconds: 2));
      expect(changed, 1);
      expect((await r.openOrders('t1')).where((o) => o['paid_at'] == null), isEmpty);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('tips page shows the totals at 320 px', (t) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
    final o = (await r.createOrder('t1', null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'kt'))['id'] as String;
    await r.payOrder(o, 'cash');
    await r.recordTip(o, 'cash', 12.5);
    await t.pumpWidget(MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: TipsPage(repo: r, tenantId: 't1')));
    await t.pumpAndSettle();
    expect(find.text('12.50 ج'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
