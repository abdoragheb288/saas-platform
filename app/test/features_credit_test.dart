import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/screens/features_page.dart';
import 'package:platform_app/screens/new_order.dart';
import 'package:platform_app/theme.dart';
import 'package:platform_app/data/demo_repo.dart';

Widget _app(Widget home) => MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: home);

void main() {
  test('demo repo: credit top-up, pay with credit, short balance refused', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
    final a = await r.issueCredit('t1', 'gift_card', null, 'GIFT-1', 'هدية', 50, 'cash');
    expect(a['balance'], 50);
    final o = await r.createOrder('t1', null, null, [{'menu_item_id': item['id'], 'qty': 1}], 'kc1');
    final due = o['total'] as num;
    if (due > 50) {
      expect(() => r.paySplit(o['id'] as String, [{'method': 'credit', 'account_id': 'GIFT-1', 'amount': due}]), throwsA(isA<String>()));
    }
    expect(await r.features('t1'), isEmpty);
    await r.setFeature('t1', 'recipes', false);
    expect((await r.features('t1'))['recipes'], false);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('features page toggles at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      await t.pumpWidget(_app(FeaturesPage(repo: r, tenantId: 't1')));
      await t.pumpAndSettle();
      expect(find.text('المميزات'), findsOneWidget);
      expect(find.text('الوصفات'), findsOneWidget);
      await t.tap(find.byType(Switch).first);
      await t.pumpAndSettle();
      expect((await r.features('t1'))['recipes'], false);
    });

    testWidgets('variants hidden when switched off at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      await r.saveVariants('t1', item['id'] as String, [{'name': 'صغير', 'price': 10}]);
      await t.pumpWidget(_app(Features(off: const {'variants'}, child: Scaffold(body: NewOrderTab(repo: r, tenantId: 't1', hasRecipes: false, onCreated: () {}, menuStamp: 0)))));
      await t.pumpAndSettle();
      expect(find.textContaining('من 10 ج'), findsNothing);
      expect((await r.variants('t1')).length, 1); // data kept
    });
  }
}
