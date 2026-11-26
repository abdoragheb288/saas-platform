import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/logic/cart.dart';
import 'package:platform_app/screens/supermarket_pack.dart';

void main() {
  test('cart snapshot and restore keep lines and quantities', () {
    final a = Cart()..add('x')..add('x')..add('y|v1');
    final b = Cart()..restore(a.snapshot());
    expect(b.qtyOf('x'), 2);
    expect(b.qtyOf('y|v1'), 1);
    expect(b.itemCount, 3);
  });

  test('demo: hold, list, recall once', () async {
    final r = DemoRepo();
    final id = await r.holdCart('t', ' طاولة 1 ', [{'k': 'x', 'qty': 2}]);
    expect((await r.heldCarts('t')).single['label'], 'طاولة 1');
    expect((await r.recallCart(id)).length, 1);
    expect(r.recallCart(id), throwsA(isA<String>()));
    expect(r.holdCart('t', ' ', [{'k': 'x', 'qty': 1}]), throwsA(isA<String>()));
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('supplier deals page fits at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(locale: const Locale('ar'), home: Directionality(textDirection: TextDirection.rtl, child: Features(off: const {}, child: SupplierDealsPage(repo: DemoRepo(), tenantId: 't')))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('اتفاق جديد'), findsOneWidget);
    });
  }
}
