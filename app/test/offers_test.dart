import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/main.dart';
import 'package:platform_app/screens/offers.dart';
import 'package:platform_app/theme.dart';

void main() {
  test('demo repo: promotion and price list rules', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
    final price = item['price'] as num;
    final o = await r.createOrder('t1', null, null, [{'menu_item_id': item['id'], 'qty': 2}], 'k1');
    final p = await r.savePromotion('t1', null, 'خصم 10', 'percent', 10, 0, true);
    await r.savePromotion('t1', null, 'كبير', 'amount', 5, price * 100, true);
    expect(() => r.savePromotion('t1', null, 'خصم 10', 'percent', 5, 0, true), throwsA(isA<String>()));
    final big = (await r.promotions('t1')).firstWhere((x) => x['name'] == 'كبير')['id'] as String;
    expect(() => r.applyPromotion(o['id'] as String, big), throwsA('قيمة الطلب أقل من الحد الأدنى للعرض'));
    final d = await r.applyPromotion(o['id'] as String, p);
    expect(d['payable'], price * 2 - price * 2 / 10);
    expect((await r.applyPromotion(o['id'] as String, null))['payable'], price * 2);
    final l = await r.savePriceList('t1', null, 'جملة', true);
    await r.setPriceListItems('t1', l, [{'menu_item_id': item['id'], 'variant_id': null, 'price': 1}]);
    expect((await r.applyPriceList(o['id'] as String, l))['total'], 2);
    expect((await r.applyPriceList(o['id'] as String, null))['total'], price * 2);
    await r.applyPromotion(o['id'] as String, p);
    expect(() => r.applyPriceList(o['id'] as String, l), throwsA('شيل الخصم الأول وبعدين غيّر قائمة الأسعار'));
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('cashier applies a promotion at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      await r.createOrder('t1', null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'k1');
      await r.savePromotion('t1', null, 'خصم الجيران', 'percent', 50, 0, true);
      await t.pumpWidget(PlatformApp(repo: r));
      await t.pumpAndSettle();
      await t.tap(find.text('الكاشير'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('عرض').first);
      await t.pumpAndSettle();
      await t.tap(find.text('خصم الجيران'));
      await t.pumpAndSettle();
      final half = (item['price'] as num) / 2;
      expect(find.textContaining('${half == half.truncate() ? half.toInt() : half} ج'), findsWidgets);
      expect(t.takeException(), isNull);
    });
    testWidgets('offers page at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      await r.savePromotion('t1', null, 'عرض طويل جدًا جدًا جدًا جدًا جدًا جدًا جدًا', 'percent', 10, 100, true);
      await r.savePriceList('t1', null, 'جملة', true);
      await t.pumpWidget(MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: OffersPage(repo: r, tenantId: 't1', canEdit: true)));
      await t.pumpAndSettle();
      expect(find.textContaining('10%'), findsOneWidget);
      await t.tap(find.text('قوائم الأسعار'));
      await t.pumpAndSettle();
      expect(find.text('جملة'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
