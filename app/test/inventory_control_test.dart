import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/screens/inventory_control.dart';

Future<num> _stock(DemoRepo r, String id) async => (await r.materials('t')).firstWhere((m) => m['id'] == id)['stock'] as num;

void main() {
  test('waste moves stock down once and shows in the report', () async {
    final r = DemoRepo();
    final s0 = await _stock(r, 'r1');
    await r.recordWaste('r1', 100, 'وقع');
    expect(await _stock(r, 'r1'), s0 - 100);
    expect((await r.wasteReport('t')).first['qty'], 100);
    expect(() => r.recordWaste('r1', 999999, 'x'), throwsA(isA<String>()));
    expect(() => r.recordWaste('r1', 1, '  '), throwsA(isA<String>()));
  });

  test('stocktake posts the difference once', () async {
    final r = DemoRepo();
    final s0 = await _stock(r, 'r2');
    final sid = await r.startStocktake('t', 'k1');
    await r.setStocktakeCount(sid, 'r2', s0 - 30);
    expect((await r.postStocktake(sid))['adjusted'], 1);
    expect(await _stock(r, 'r2'), s0 - 30);
    expect((await r.postStocktake(sid))['repeat'], true);
    expect(await _stock(r, 'r2'), s0 - 30);
  });

  test('purchase order receives once; supplier balance = bought - paid', () async {
    final r = DemoRepo();
    final sup = await r.saveSupplier('t', 'مورد');
    final s0 = await _stock(r, 'r3');
    final po = await r.createPurchaseOrder('t', sup, null, [{'raw_material_id': 'r3', 'qty': 500, 'est_total': 50}], 'ko');
    expect(await r.createPurchaseOrder('t', sup, null, [{'raw_material_id': 'r3', 'qty': 500}], 'ko'), po);
    await r.receivePurchaseOrder(po);
    await r.receivePurchaseOrder(po);
    expect(await _stock(r, 'r3'), s0 + 500);
    expect((await r.supplierBalances('t')).firstWhere((b) => b['supplier_id'] == sup)['balance'], 50);
    await r.paySupplier('t', sup, 20, null, 'kp');
    await r.paySupplier('t', sup, 20, null, 'kp');
    expect((await r.supplierBalances('t')).firstWhere((b) => b['supplier_id'] == sup)['balance'], 30);
    expect(() => r.cancelPurchaseOrder(po), throwsA(isA<String>()));
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('inventory control page fits at ${w.toInt()} px and respects switches', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo();
      Widget app(Set<String> off) => MaterialApp(
            locale: const Locale('ar'),
            home: Directionality(textDirection: TextDirection.rtl, child: Features(off: off, child: InventoryControlPage(repo: r, tenantId: 't'))),
          );
      await t.pumpWidget(app({}));
      await t.pumpAndSettle();
      expect(find.text('الجرد'), findsWidgets);
      expect(find.text('أوامر الشراء'), findsOneWidget);
      expect(find.text('الهالك'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('الموردين'));
      await t.tap(find.text('الموردين'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('الهالك'));
      await t.tap(find.text('الهالك'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(app({'stocktake', 'purchase_orders', 'supplier_ledger', 'wastage'}));
      await t.pumpAndSettle();
      expect(find.textContaining('مقفولة'), findsOneWidget);
    });
  }
}
