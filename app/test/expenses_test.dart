import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/screens/expenses.dart';

void main() {
  test('expenses: idempotent, voided rows leave the total, bad input refused', () async {
    final r = DemoRepo();
    final a = await r.recordExpense('t', 150.5, 'إيجار', null, 'k1');
    expect(await r.recordExpense('t', 150.5, 'إيجار', null, 'k1'), a);
    await r.recordExpense('t', 50, 'كهرباء ومياه', 'فاتورة', 'k2');
    expect((await r.expenseReport('t'))['total'], 200.5);
    await r.voidExpense(a);
    final rep = await r.expenseReport('t');
    expect(rep['total'], 50);
    expect((rep['by_category'] as List).length, 1);
    expect(() => r.recordExpense('t', 0, 'x', null, 'k3'), throwsA(isA<String>()));
    expect(() => r.recordExpense('t', 5, '  ', null, 'k4'), throwsA(isA<String>()));
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('expenses page adds and voids at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo();
      await t.pumpWidget(MaterialApp(locale: const Locale('ar'), home: Directionality(textDirection: TextDirection.rtl, child: ExpensesPage(repo: r, tenantId: 't'))));
      await t.pumpAndSettle();
      expect(find.text('لسه مفيش مصروفات مسجلة'), findsOneWidget);
      await t.tap(find.text('تسجيل مصروف'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '120');
      await t.tap(find.text('حفظ'));
      await t.pumpAndSettle();
      expect(find.text('إيجار'), findsWidgets);
      expect((await r.expenseReport('t'))['total'], 120);
      await t.tap(find.byIcon(Icons.delete_outline));
      await t.pumpAndSettle();
      expect((await r.expenseReport('t'))['total'], 0);
      expect(t.takeException(), isNull);
    });
  }
}
