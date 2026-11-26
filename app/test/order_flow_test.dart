import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/data/repo.dart';
import 'package:platform_app/main.dart';

Future<DemoRepo> open(WidgetTester t, {Size size = const Size(420, 860)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final repo = DemoRepo(loginAs: 'cafe@example.com');
  await t.pumpWidget(PlatformApp(repo: repo));
  await t.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('order -> prepare -> cashier -> daily report', (t) async {
    final repo = await open(t);
    expect(find.text('طلب جديد'), findsOneWidget);
    expect(find.text('عصير برتقال'), findsOneWidget);
    expect(find.text('ساندوتش جبنة'), findsNothing, reason: 'inactive items are not offered');

    await t.tap(find.text('لاتيه'));
    await t.tap(find.text('لاتيه'));
    await t.tap(find.text('كرواسون'));
    await t.pump();
    expect(find.textContaining('3 صنف'), findsOneWidget);
    expect(find.textContaining('121 ج'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'طاولة'), 'T4');
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    expect(find.textContaining('تم تسجيل الطلب رقم 1'), findsOneWidget);
    expect(find.textContaining('اضغط على الأصناف'), findsOneWidget, reason: 'cart is cleared after a successful order');

    await t.tap(find.text('التحضير'));
    await t.pumpAndSettle();
    expect(find.text('2 × لاتيه'), findsOneWidget);
    expect(find.text('T4'), findsOneWidget);
    await t.tap(find.text('بدء التحضير'));
    await t.pumpAndSettle();
    await t.tap(find.text('الطلب جاهز'));
    await t.pumpAndSettle();
    expect(find.text('تم التسليم'), findsOneWidget, reason: 'a ready order waits to be handed over');

    await t.tap(find.text('الكاشير'));
    await t.pumpAndSettle();
    expect(find.text('121 ج'), findsWidgets);
    await t.tap(find.text('نقدًا'));
    await t.pumpAndSettle();
    expect(find.textContaining('تسجيل تحصيل 121 ج نقدًا'), findsOneWidget);
    await t.tap(find.text('تم الاستلام'));
    await t.pumpAndSettle();
    expect(find.text('مفيش طلبات مستنية تحصيل'), findsOneWidget);

    await t.tap(find.text('التحضير'));
    await t.pumpAndSettle();
    expect(find.text('اتحصّل نقدًا'), findsOneWidget, reason: 'paid but still to be handed over');
    await t.tap(find.text('تم التسليم'));
    await t.pumpAndSettle();
    expect(find.textContaining('مفيش طلبات محتاجة'), findsOneWidget);

    await t.tap(find.text('التقرير'));
    await t.pumpAndSettle();
    expect(find.text('المحصّل'), findsOneWidget);
    expect(find.text('121 ج'), findsWidgets);
    expect(find.text('الأكثر مبيعًا'), findsOneWidget);
    expect((await repo.dailyReport('t1', null))['paid_count'], 1);
  });

  testWidgets('server rules: no skipping, retry-safe payment, no cancel after payment', (t) async {
    final repo = await open(t);
    final o = await repo.createOrder('t1', null, null, [{'menu_item_id': 'm1', 'qty': 1}], 'k1');
    final id = o['id'] as String;
    await expectLater(repo.setOrderStatus(id, 'ready'), throwsA(isA<String>()));
    await expectLater(repo.setOrderStatus(id, 'served'), throwsA(isA<String>()));
    await repo.payOrder(id, 'card'); // paying first is allowed
    await repo.payOrder(id, 'card'); // same method again: harmless retry
    await expectLater(repo.payOrder(id, 'cash'), throwsA(isA<String>()));
    await expectLater(repo.setOrderStatus(id, 'cancelled'), throwsA(isA<String>()));
    for (final st in ['preparing', 'preparing', 'ready', 'served']) {
      await repo.setOrderStatus(id, st);
    }
    expect(await repo.openOrders('t1'), isEmpty, reason: 'served and paid is finished');
    await expectLater(repo.createOrder('t1', null, null, [{'menu_item_id': 'm5', 'qty': 1}], 'k2'), throwsA(isA<String>()));
    await expectLater(repo.createOrder('t1', null, null, [], 'k3'), throwsA(isA<String>()));
    final same = await repo.createOrder('t1', null, null, [{'menu_item_id': 'm1', 'qty': 1}], 'k1');
    expect(same['id'], id, reason: 'same key returns the same order');
  });

  testWidgets('pay first, then prepare and hand over; unpaid shows in the report', (t) async {
    final repo = await open(t);
    final a = await repo.createOrder('t1', null, null, [{'menu_item_id': 'm1', 'qty': 2}], 'a');
    await repo.createOrder('t1', null, null, [{'menu_item_id': 'm4', 'qty': 1}], 'b');
    await repo.payOrder(a['id'] as String, 'cash');
    final r = await repo.dailyReport('t1', null);
    expect(r['paid_count'], 1);
    expect(r['unpaid_count'], 1);
    expect(r['open_count'], 2);
  });

  testWidgets('a lost reply does not create a second order when the user taps again', (t) async {
    final repo = _FlakyRepo();
    t.view.physicalSize = const Size(420, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(PlatformApp(repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.text('لاتيه'));
    await t.pump();
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    expect(find.textContaining('تعذر الاتصال'), findsOneWidget);
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    expect(find.textContaining('تم تسجيل الطلب رقم 1'), findsOneWidget);
    expect((await repo.openOrders('t1')).length, 1, reason: 'the retry reused the first order');
  });

  testWidgets('the whole flow fits a 320px phone without overflow', (t) async {
    await open(t, size: const Size(320, 640));
    await t.tap(find.text('لاتيه'));
    await t.pump();
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    for (final tab in ['التحضير', 'الكاشير', 'التقرير', 'القائمة']) {
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('cancel asks for confirmation and removes the order from the kitchen', (t) async {
    final repo = await open(t);
    await repo.createOrder('t1', 'T9', null, [{'menu_item_id': 'm3', 'qty': 2}], 'k4');
    await t.tap(find.text('التحضير'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(find.textContaining('إلغاء الطلب رقم 1'), findsOneWidget);
    await t.tap(find.text('إلغاء الطلب'));
    await t.pumpAndSettle();
    expect(find.textContaining('مفيش طلبات محتاجة'), findsOneWidget);
  });

  testWidgets('menu management tab is available to the owner of the business', (t) async {
    await open(t);
    await t.tap(find.text('القائمة'));
    await t.pumpAndSettle();
    expect(find.text('قائمة الأصناف'), findsOneWidget);
    await t.tap(find.text('صنف').first);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'اسم الصنف'), 'كابتشينو');
    await t.enterText(find.widgetWithText(TextField, 'السعر (جنيه)'), '-5');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('السعر لازم يكون رقم من 0 لـ 100000'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'السعر (جنيه)'), '50');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('كابتشينو'), findsOneWidget);
  });
}

/// First create call reaches the "server" but the reply is lost, as on a dropped connection.
class _FlakyRepo extends DemoRepo {
  _FlakyRepo() : super(loginAs: 'cafe@example.com');
  bool failed = false;
  @override
  Future<Rec> createOrder(String t, String? table, String? note, List<Map<String, dynamic>> lines, String key) async {
    final r = await super.createOrder(t, table, note, lines, key);
    if (!failed) {
      failed = true;
      throw 'تعذر الاتصال. اتأكد من الإنترنت وحاول تاني';
    }
    return r;
  }
}
