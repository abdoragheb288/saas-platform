import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/data/repo.dart';
import 'package:platform_app/screens/tenant_home.dart';

class _Empty extends DemoRepo {
  String? type;
  @override
  Future<List<Rec>> myTenants() async => [];
  @override
  Future<String> createTenant(String name, String planCode, {String businessType = 'restaurant'}) async {
    type = businessType;
    return 't1';
  }
}

void main() {
  testWidgets('create business: type picker defaults to restaurant and sends the chosen type', (t) async {
    t.view.physicalSize = const Size(390, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = _Empty();
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      home: Directionality(textDirection: TextDirection.rtl, child: TenantHome(repo: repo, me: const Me('u1', 'o@example.com', false, false, {}), onSignOut: () {})),
    ));
    await t.pumpAndSettle();
    expect(find.text('نوع النشاط'), findsOneWidget);
    expect(tester(t, 'مطعم').selected, true);
    expect(tester(t, 'عطور').selected, false);
    await t.tap(find.text('عطور'));
    await t.pump();
    expect(tester(t, 'عطور').selected, true);
    expect(tester(t, 'مطعم').selected, false);
    await t.enterText(find.byType(TextField), 'برفان');
    await t.tap(find.text('إنشاء'));
    await t.pumpAndSettle();
    expect(repo.type, 'perfume');
  });

  test('suppliers: add, duplicate refused; purchase accepts a supplier id', () async {
    final repo = DemoRepo();
    expect((await repo.suppliers('t1')).length, 2);
    await repo.saveSupplier('t1', 'مورد جديد');
    expect((await repo.suppliers('t1')).length, 3);
    expect(repo.saveSupplier('t1', 'مورد جديد'), throwsA(isA<String>()));
    final r = await repo.receivePurchase('t1', 'مورد جديد', null, [
      {'raw_material_id': 'r1', 'qty': 100, 'line_total': 60},
    ], 'ks1', supplierId: 's3');
    expect(r['repeat'], false);
  });

  test('a stock item can be linked to one product only; unlink clears it', () async {
    final repo = DemoRepo();
    await repo.linkMaterialProduct('r1', 'p-x');
    expect((await repo.materials('t1')).firstWhere((m) => m['id'] == 'r1')['kind'], 'product');
    expect(repo.linkMaterialProduct('r2', 'p-x'), throwsA(isA<String>()));
    await repo.linkMaterialProduct('r1', null);
    expect((await repo.materials('t1')).firstWhere((m) => m['id'] == 'r1')['kind'], 'ingredient');
  });
}

ChoiceChip tester(WidgetTester t, String label) => t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
