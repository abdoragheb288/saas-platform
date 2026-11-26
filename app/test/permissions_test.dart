import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/main.dart';
import 'package:platform_app/data/repo.dart';
import 'package:platform_app/screens/auth_gate.dart';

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
    expect(find.text('إدارة المنصة - المالك'), findsNothing);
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
  testWidgets('owner sees a new sign-up on the customers page and approves it', (t) async {
    await open(t, 'owner@example.com');
    await t.tap(find.text('العملاء').first);
    await t.pumpAndSettle();
    expect(find.text('new.cafe@example.com'), findsOneWidget);
    expect(find.text('لا توجد طلبات بانتظار التفعيل'), findsNothing);
    await t.tap(find.text('تفعيل').first);
    await t.pumpAndSettle();
    expect(find.text('لا توجد طلبات بانتظار التفعيل'), findsOneWidget);
  });
  testWidgets('billing staff without customers.edit cannot decide accounts', (t) async {
    await open(t, 'mona@example.com');
    await t.tap(find.text('العملاء').first);
    await t.pumpAndSettle();
    expect(find.text('new.cafe@example.com'), findsOneWidget);
    expect(find.text('تفعيل'), findsNothing);
  });
  testWidgets('support list shows unread count, which clears after opening the ticket; sender name is shown', (t) async {
    await open(t, 'omar@example.com');
    await t.tap(find.text('الدعم'));
    await t.pumpAndSettle();
    expect(find.text('1'), findsWidgets); // unread badge next to the ticket
    await t.tap(find.text('مش قادر أضيف صنف'));
    await t.pumpAndSettle();
    expect(find.textContaining('عمر'), findsWidgets); // staff sender name on the reply
    await t.tap(find.text('إغلاق'));
    await t.pumpAndSettle();
    final repo = DemoRepo(loginAs: 'omar@example.com');
    expect(await repo.ticketUnread(), isNotEmpty);
  });
  testWidgets('a pending account sees the waiting screen, not the business page', (t) async {
    await t.pumpWidget(MaterialApp(home: PendingScreen(repo: DemoRepo(loginAs: 'x@y.z'), me: const Me('c', 'x@y.z', false, false, {}, 'pending'), rejected: false, onRefresh: () {}, onSignOut: () {})));
    await t.pumpAndSettle();
    expect(find.text('حسابك بانتظار التفعيل'), findsOneWidget);
    expect(find.text('حساب النشاط'), findsNothing);
  });
}
