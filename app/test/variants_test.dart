import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/screens/new_order.dart';
import 'package:platform_app/theme.dart';
import 'package:platform_app/data/demo_repo.dart';

void main() {
  test('demo repo: variants price the line, unknown variant is refused, duplicates refused', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).first;
    await r.saveVariants(t, item['id'] as String, [{'name': 'كبير', 'price': 99}]);
    final v = (await r.variants(t)).first;
    final o = await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'variant_id': v['id'], 'qty': 2}], 'k1');
    expect(o['total'], 198);
    expect(() => r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'variant_id': 'nope', 'qty': 1}], 'k2'), throwsA(isA<String>()));
    expect(() => r.saveVariants(t, item['id'] as String, [{'name': 'a', 'price': 1}, {'name': 'a', 'price': 2}]), throwsA(isA<String>()));
    final plain = await r.createOrder(t, null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'k3');
    expect(plain['total'], item['price']);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('cashier picks a size at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      await r.saveVariants('t1', item['id'] as String, [{'name': 'صغير', 'price': 10}, {'name': 'كبير جدًا بحجم طويل', 'price': 40}]);
      await t.pumpWidget(MaterialApp(
        theme: Ds.theme(),
        builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!),
        home: Scaffold(body: NewOrderTab(repo: r, tenantId: 't1', hasRecipes: false, onCreated: () {}, menuStamp: 0)),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('من 10 ج'), findsOneWidget);
      await t.tap(find.text('${item['name']}'));
      await t.pumpAndSettle();
      expect(find.text('اختار الحجم أو النوع'), findsOneWidget);
      await t.tap(find.text('كبير جدًا بحجم طويل'));
      await t.pumpAndSettle();
      expect(find.textContaining('40 ج'), findsWidgets);
      await t.tap(find.text('مراجعة الطلب'));
      await t.pumpAndSettle();
      expect(find.textContaining('كبير جدًا بحجم طويل'), findsWidgets);
      await t.tap(find.text('تسجيل الطلب'));
      await t.pumpAndSettle();
      expect(find.textContaining('تم تسجيل الطلب رقم 1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
