import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/logic/cart.dart';
import 'package:platform_app/screens/new_order.dart';
import 'package:platform_app/theme.dart';

void main() {
  test('cart keys: add-ons are sorted, split from the base line, and sent as modifier_ids', () {
    final k = Cart.lineKey('m1', null, ['b', 'a']);
    expect(k, 'm1||a,b');
    expect(Cart.itemOf(k), 'm1');
    expect(Cart.variantOf(k), isNull);
    expect(Cart.modsOf(k), ['a', 'b']);
    expect(Cart.baseKey(k), 'm1');
    final kv = Cart.lineKey('m1', 'v1', ['a']);
    expect(Cart.baseKey(kv), 'm1|v1');
    final c = Cart()..modPrice = {'a': 5, 'b': 2.5};
    c.add(k);
    c.add(k);
    c.add('m1');
    expect(c.total({'m1': 10}), 2 * 17.5 + 10);
    final lines = c.toLines();
    expect(lines.firstWhere((l) => l.containsKey('modifier_ids'))['modifier_ids'], ['a', 'b']);
    expect(lines.firstWhere((l) => !l.containsKey('modifier_ids'))['qty'], 1);
    c.modPrice = {'a': 5};
    c.retainOnly({'m1'});
    expect(c.lineCount, 1); // the line with a removed add-on is dropped
  });

  test('demo repo: add-ons price the line, unknown or inactive are refused, repricing keeps them', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).first;
    await r.saveModifier(t, null, 'لبن لوز', 15, true);
    final m = (await r.modifiers(t)).first;
    final o = await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 2, 'modifier_ids': [m['id']]}], 'k1');
    expect(o['total'], ((item['price'] as num) + 15) * 2);
    expect(() => r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1, 'modifier_ids': ['nope']}], 'k2'), throwsA(isA<String>()));
    expect(() => r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1, 'modifier_ids': [m['id'], m['id']]}], 'k3'), throwsA(isA<String>()));
    await r.saveModifier(t, m['id'] as String, 'لبن لوز', 15, false);
    expect(() => r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1, 'modifier_ids': [m['id']]}], 'k4'), throwsA(isA<String>()));
    await r.applyPriceList(o['id'] as String, null);
    final again = (await r.openOrders(t)).firstWhere((x) => x['id'] == o['id']);
    expect(again['total'], ((item['price'] as num) + 15) * 2);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('cashier ticks add-ons at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      await r.saveModifier('t1', null, 'لبن لوز بإضافة طويلة', 15, true);
      await r.saveModifier('t1', null, 'شوت', 10, true);
      await t.pumpWidget(MaterialApp(
        theme: Ds.theme(),
        builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!),
        home: Scaffold(body: NewOrderTab(repo: r, tenantId: 't1', hasRecipes: false, onCreated: () {}, menuStamp: 0)),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('${item['name']}'));
      await t.pumpAndSettle();
      expect(find.text('إضافات'), findsOneWidget);
      await t.tap(find.textContaining('لبن لوز بإضافة طويلة'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('إضافة  '));
      await t.pumpAndSettle();
      await t.tap(find.text('مراجعة الطلب'));
      await t.pumpAndSettle();
      expect(find.textContaining('+ لبن لوز بإضافة طويلة'), findsWidgets);
      await t.tap(find.text('تسجيل الطلب'));
      await t.pumpAndSettle();
      expect(find.textContaining('تم تسجيل الطلب رقم 1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
