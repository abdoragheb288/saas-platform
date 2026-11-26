import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/screens/stock_branch.dart';
import 'package:platform_app/theme.dart';

Widget _app(Widget w) => MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: w);

void main() {
  test('demo repo: branch rules and a transfer that sends once', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final b2 = await r.createBranch('t1', 'فرع المعادي');
    expect(() => r.createBranch('t1', 'فرع المعادي'), throwsA(isA<String>()));
    final m = (await r.materials('t1')).first;
    final before = m['stock'] as num;
    final a = await r.transferStock(m['id'] as String, b2, 100, null, 'k1');
    final again = await r.transferStock(m['id'] as String, b2, 100, null, 'k1');
    expect([a['repeat'], again['repeat'], a['id'] == again['id']], [false, true, true]);
    final mats = await r.materials('t1');
    expect(mats.firstWhere((x) => x['id'] == m['id'])['stock'], before - 100);
    expect(mats.firstWhere((x) => '${x['name']}'.contains('فرع المعادي'))['stock'], 100);
    expect(() => r.transferStock(m['id'] as String, b2, 99999999, null, 'k2'), throwsA(isA<String>()));
  });

  test('demo repo: expiring list and write-off', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    final m = (await r.materials('t1')).first;
    final id = m['id'] as String, before = m['stock'] as num;
    await r.addBatch(id, 50, DateTime.now().subtract(const Duration(days: 3)), null);
    await r.addBatch(id, 20, DateTime.now().add(const Duration(days: 60)), null);
    final list = await r.expiringBatches('t1', 14);
    expect(list.length, 1);
    expect(list.first['expired'], true);
    expect(await r.writeOffBatch(list.first['id'] as String), 50);
    expect((await r.materials('t1')).firstWhere((x) => x['id'] == id)['stock'], before + 20);
    expect(await r.expiringBatches('t1', 14), isEmpty);
  });

  testWidgets('transfers page asks for a second branch first', (tester) async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    await tester.pumpWidget(_app(TransfersPage(repo: r, tenantId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('ضيف فرع تاني'), findsOneWidget);
    expect(find.text('ضيف فرع تاني الأول وبعدين حوّل له مخزون'), findsOneWidget);
  });

  testWidgets('transfers page lists materials once there is a second branch', (tester) async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    await r.createBranch('t1', 'فرع 2');
    await tester.pumpWidget(_app(TransfersPage(repo: r, tenantId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('بن'), findsOneWidget);
    await tester.tap(find.text('بن'));
    await tester.pumpAndSettle();
    FilledButton btn() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'حوّل'));
    expect(btn().onPressed, isNull);
    await tester.tap(find.text('فرع 2'));
    await tester.enterText(find.byType(TextField).first, '10');
    await tester.pump();
    expect(btn().onPressed, isNotNull);
  });

  testWidgets('batches page shows the empty state and the add button', (tester) async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    await tester.pumpWidget(_app(BatchesPage(repo: r, tenantId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('وارد جديد'), findsOneWidget);
    expect(find.text('مفيش دفعات منتهية أو قربت تنتهي خلال أسبوعين'), findsOneWidget);
  });
}
