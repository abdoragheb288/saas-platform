import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/main.dart';

Future<void> open(WidgetTester t, String user) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(PlatformApp(repo: DemoRepo(loginAs: user)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('owner sees team and audit sections', (t) async {
    await open(t, 'owner@example.com');
    expect(find.text('فريق الإدارة'), findsOneWidget);
    expect(find.text('سجل العمليات'), findsOneWidget);
    expect(find.text('الدعم'), findsOneWidget);
  });
  testWidgets('support staff: no team/audit/plans-edit sections', (t) async {
    await open(t, 'omar@example.com');
    expect(find.text('فريق الإدارة'), findsNothing);
    expect(find.text('سجل العمليات'), findsNothing);
    expect(find.text('الدعم'), findsOneWidget);
  });
  testWidgets('billing staff: no support/team, has audit', (t) async {
    await open(t, 'mona@example.com');
    expect(find.text('الدعم'), findsNothing);
    expect(find.text('فريق الإدارة'), findsNothing);
    expect(find.text('سجل العمليات'), findsOneWidget);
  });
  testWidgets('customer without staff role lands on business view', (t) async {
    await open(t, 'someone@shop.com');
    expect(find.text('حساب النشاط'), findsOneWidget);
    expect(find.text('لوحة مالك المنصة'), findsNothing);
  });
  testWidgets('support staff can open a ticket thread and reply; billing staff cannot reach tickets', (t) async {
    await open(t, 'omar@example.com');
    await t.tap(find.text('الدعم'));
    await t.pumpAndSettle();
    await t.tap(find.text('مش قادر أضيف صنف'));
    await t.pumpAndSettle();
    expect(find.text('مش قادر أضيف صنف جديد'), findsOneWidget);
    expect(find.text('ملاحظة داخلية'), findsOneWidget); // internal-note option only for staff with support.edit
    await t.enterText(find.byType(TextField), 'نراجع الموضوع');
    await t.tap(find.byIcon(Icons.send));
    await t.pumpAndSettle();
    expect(find.text('نراجع الموضوع'), findsOneWidget);
  });
}
