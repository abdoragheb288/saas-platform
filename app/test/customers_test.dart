import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/screens/customers.dart';
import 'package:platform_app/theme.dart';

Future<DemoRepo> show(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final repo = DemoRepo(loginAs: 'cafe@example.com');
  await t.pumpWidget(MaterialApp(
    theme: Ds.theme(),
    builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
    home: CustomersPage(repo: repo, tenantId: 't1', canAdjustPoints: true),
  ));
  await t.pumpAndSettle();
  return repo;
}

void main() {
  test('demo repo rules', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final id = await r.saveCustomer('t1', null, 'منى', '01012345678', null);
    expect(() => r.saveCustomer('t1', null, 'تانية', '01012345678', null), throwsA('رقم التليفون ده مسجّل لعميل تاني'));
    await r.saveCustomer('t1', id, 'منى محمد', '01012345678', 'vip');
    expect((await r.customers('t1')).single['name'], 'منى محمد');
    expect(await r.adjustLoyalty(id, 50, 'x'), 50);
    expect(() => r.adjustLoyalty(id, -60, 'x'), throwsA('رصيد النقاط مش كفاية'));
  });

  test('barcode unique and brand reused', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final a = await r.saveMenuItem('t1', null, 'قميص', 100, true, barcode: '6221', brandName: 'Nike');
    await r.saveMenuItem('t1', null, 'بنطلون', 200, true, brandName: 'Nike');
    expect((await r.brands('t1')).length, 1);
    expect(() => r.saveMenuItem('t1', null, 'جاكت', 300, true, barcode: '6221'), throwsA('الباركود ده مستخدم لصنف تاني'));
    await r.saveMenuItem('t1', a, 'قميص', 110, true, barcode: '6221');
    expect((await r.menu('t1')).firstWhere((m) => m['id'] == a)['barcode'], '6221');
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('customers add, search, summary at ${w.toInt()} px', (t) async {
      await show(t, Size(w, 780));
      expect(find.textContaining('لسه مفيش عملاء'), findsOneWidget);
      await t.tap(find.text('عميل'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'الاسم'), 'منى');
      await t.enterText(find.widgetWithText(TextField, 'التليفون (اختياري)'), '01012345678');
      await t.tap(find.text('حفظ'));
      await t.pumpAndSettle();
      expect(find.text('منى'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'zzz');
      await t.pump();
      expect(find.text('مفيش نتيجة'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '0101');
      await t.pump();
      await t.tap(find.text('منى'));
      await t.pumpAndSettle();
      expect(find.text('إجمالي الشراء'), findsOneWidget);
      expect(find.text('النقاط'), findsWidgets);
      expect(tester(t), isNull);
    });
  }
}

Object? tester(WidgetTester t) => t.takeException();
