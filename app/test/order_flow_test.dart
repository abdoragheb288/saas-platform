import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/data/repo.dart';
import 'package:platform_app/main.dart';
import 'package:platform_app/screens/catalog_admin.dart';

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
    // the grid is taller than the screen: scroll the last section into view first
    await t.scrollUntilVisible(find.text('عصير برتقال'), 120, scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)));
    expect(find.text('عصير برتقال'), findsOneWidget);
    expect(find.text('ساندوتش جبنة'), findsNothing, reason: 'inactive items are not offered');

    await t.tap(find.text('لاتيه'));
    await t.tap(find.text('لاتيه'));
    await t.tap(find.text('كرواسون'));
    await t.pump();
    expect(find.textContaining('3 صنف'), findsOneWidget);
    expect(find.textContaining('121 ج'), findsOneWidget);
    await t.tap(find.text('مراجعة الطلب'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'طاولة'), 'T4');
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    expect(find.textContaining('تم تسجيل الطلب رقم 1'), findsOneWidget);
    expect(find.textContaining('اضغط على المنتج'), findsOneWidget, reason: 'cart is cleared after a successful order');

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
    await t.tap(find.text('مراجعة الطلب'));
    await t.pumpAndSettle();
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    // the reply was lost: the order is kept on the device with its key (offline queue), not retried by hand
    expect(find.textContaining('اتحفظ على الجهاز'), findsOneWidget);
    expect(find.text('1 طلب مستني الإرسال من الجهاز ده'), findsOneWidget);
    await t.tap(find.text('ابعت دلوقتي'));
    await t.pumpAndSettle();
    expect(find.text('1 طلب مستني الإرسال من الجهاز ده'), findsNothing);
    expect((await repo.openOrders('t1')).length, 1, reason: 'the replay reused the first order, no second one');
  });

  testWidgets('the whole flow fits a 320px phone without overflow', (t) async {
    await open(t, size: const Size(320, 640));
    await t.tap(find.text('لاتيه'));
    await t.pump();
    await t.tap(find.text('مراجعة الطلب'));
    await t.pumpAndSettle();
    await t.tap(find.text('تسجيل الطلب'));
    await t.pumpAndSettle();
    for (final tab in ['التحضير', 'الكاشير', 'التقرير', 'القائمة']) {
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
    }
    for (final seg in ['التصنيفات', 'المواد الخام']) {
      await t.tap(find.textContaining(seg));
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

  testWidgets('catalogue: categories, products with recipe, raw materials and stock', (t) async {
    final repo = await open(t);
    await t.tap(find.text('القائمة'));
    await t.pumpAndSettle();
    expect(find.text('المنتجات'), findsWidgets);
    expect(find.text('مشروبات ساخنة'), findsWidgets);
    // new category
    await t.tap(find.text('التصنيفات'));
    await t.pumpAndSettle();
    await t.tap(find.text('تصنيف'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'اسم التصنيف'), 'حلويات');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('حلويات'), findsOneWidget);
    // new product with a recipe
    await t.tap(find.text('المنتجات'));
    await t.pumpAndSettle();
    await t.tap(find.text('منتج'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'اسم المنتج'), 'كابتشينو');
    await t.enterText(find.widgetWithText(TextField, 'السعر (جنيه)'), '-5');
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('السعر لازم يكون رقم من 0 لـ 100000'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'السعر (جنيه)'), '50');
    await t.ensureVisible(find.text('إضافة مكوّن'));
    await t.tap(find.text('إضافة مكوّن'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.textContaining('اختار المادة الخام'), findsOneWidget, reason: 'an empty ingredient row is refused');
    await t.tap(find.byTooltip('حذف المكوّن'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'ابحث في المنتجات'), 'كابتش');
    await t.pumpAndSettle();
    expect(find.text('كابتشينو'), findsOneWidget);
    // recipe and stock through the repo
    final id = (await repo.menu('t1')).firstWhere((m) => m['name'] == 'كابتشينو')['id'] as String;
    await repo.setRecipe(id, [{'raw_material_id': 'r1', 'qty': 18}]);
    await expectLater(repo.setRecipe(id, [{'raw_material_id': 'r1', 'qty': 1}, {'raw_material_id': 'r1', 'qty': 2}]), throwsA(isA<String>()));
    final before = (await repo.materials('t1')).firstWhere((m) => m['id'] == 'r1')['stock'] as num;
    Future<num> stock() async => (await repo.materials('t1')).firstWhere((m) => m['id'] == 'r1')['stock'] as num;
    final o = await repo.createOrder('t1', null, null, [{'menu_item_id': id, 'qty': 2}], 'cap');
    expect(await stock(), before, reason: 'creating an order does not touch stock');
    await repo.setOrderStatus(o['id'] as String, 'preparing');
    expect(await stock(), before - 36, reason: 'stock is deducted when preparation starts');
    await repo.setOrderStatus(o['id'] as String, 'cancelled');
    expect(await stock(), before - 36, reason: 'cancel after preparation started returns nothing');
    final o2 = await repo.createOrder('t1', null, null, [{'menu_item_id': id, 'qty': 1}], 'cap2');
    await repo.setOrderStatus(o2['id'] as String, 'cancelled');
    expect(await stock(), before - 36, reason: 'cancel before preparation leaves stock as it was');
    await repo.adjustStock('r1', -(before - 36) + 10, 'adjust', 'test');
    final o3 = await repo.createOrder('t1', null, null, [{'menu_item_id': id, 'qty': 1}], 'cap3');
    await expectLater(repo.setOrderStatus(o3['id'] as String, 'preparing'), throwsA(isA<String>()));
    expect(await stock(), 10, reason: 'short stock blocks the start, nothing deducted');
    expect((await repo.openOrders('t1')).firstWhere((x) => x['id'] == o3['id'])['status'], 'new');
  });

  testWidgets('raw materials tab shows stock, warns on low stock and records a receipt', (t) async {
    final repo = await open(t);
    await repo.adjustStock('r1', -1700, 'adjust', 'test'); // 300 g left, below the 500 g alert
    await t.tap(find.text('القائمة'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('المواد الخام'));
    await t.pumpAndSettle();
    expect(find.textContaining('وصلت لحد التنبيه'), findsOneWidget);
    expect(find.text('قليل'), findsOneWidget);
    await t.tap(find.text('بن'));
    await t.pumpAndSettle();
    await t.tap(find.text('استلام'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'الكمية'), '2'); // kg is the default unit for grams
    await t.enterText(find.widgetWithText(TextField, 'إجمالي السعر'), '1500');
    await t.pump();
    expect(find.textContaining('750'), findsWidgets); // 750 per kg shown live
    await t.tap(find.text('تسجيل الاستلام'));
    await t.pumpAndSettle(const Duration(seconds: 3));
    expect((await repo.materials('t1')).firstWhere((m) => m['id'] == 'r1')['stock'], 2300);
    final c = (await repo.materialCosts('t1')).firstWhere((x) => x['raw_material_id'] == 'r1')['avg_cost'] as num;
    expect(c, closeTo((300 * 0.6 + 1500) / 2300, 1e-9)); // moving average over the old stock
  });

  test('purchase: several lines, retry with the same key is a no-op, bad lines are refused', () async {
    final repo = DemoRepo();
    final lines = [
      {'raw_material_id': 'r1', 'qty': 1000, 'line_total': 900},
      {'raw_material_id': 'r2', 'qty': 5000, 'line_total': 150},
    ];
    final a = await repo.receivePurchase('t1', 'مورد', null, lines, 'k1');
    final b = await repo.receivePurchase('t1', 'مورد', null, lines, 'k1');
    expect(b['repeat'], true);
    expect(a['total'], 1050);
    final mats = await repo.materials('t1');
    expect(mats.firstWhere((m) => m['id'] == 'r1')['stock'], 3000);
    expect(mats.firstWhere((m) => m['id'] == 'r2')['stock'], 15000);
    expect((await repo.purchases('t1')).length, 1);
    await expectLater(repo.receivePurchase('t1', null, null, [{'raw_material_id': 'r1', 'qty': 0, 'line_total': 5}], 'k2'), throwsA(isA<String>()));
    await expectLater(repo.receivePurchase('t1', null, null, [], 'k3'), throwsA(isA<String>()));
  });

  test('report profit counts only fully costed orders', () async {
    final repo = DemoRepo();
    Future<void> sell(String itemId) async {
      final o = await repo.createOrder('t1', null, null, [{'menu_item_id': itemId, 'qty': 1}], 'key-$itemId');
      await repo.setOrderStatus(o['id'] as String, 'preparing');
      await repo.setOrderStatus(o['id'] as String, 'ready');
      await repo.payOrder(o['id'] as String, 'cash');
    }
    await sell('m1'); // latte: costed (18g coffee + 200ml milk)
    await repo.setMaterialCost('r3', null);
    await sell('m2'); // croissant: flour has no cost now
    final r = await repo.dailyReport('t1', null);
    expect(r['costed_count'], 1);
    expect(r['uncosted_count'], 1);
    expect(r['cost'] as num, closeTo(18 * 0.6 + 200 * 0.04, 1e-9));
  });

  testWidgets('order screen: category chip filters the products', (t) async {
    await open(t);
    await t.ensureVisible(find.widgetWithText(ChoiceChip, 'مخبوزات'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'مخبوزات'));
    await t.pumpAndSettle();
    expect(find.text('لاتيه'), findsNothing);
    expect(find.text('كرواسون'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('order screen: search and cart sheet', (t) async {
    await open(t);
    await t.enterText(find.widgetWithText(TextField, 'ابحث عن منتج'), 'لاتي');
    await t.pumpAndSettle();
    expect(find.text('لاتيه'), findsOneWidget);
    expect(find.text('كرواسون'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'ابحث عن منتج'), 'xyz');
    await t.pumpAndSettle();
    expect(find.text('مفيش منتجات مطابقة'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'ابحث عن منتج'), '');
    await t.pumpAndSettle();
    await t.tap(find.text('شاي'));
    await t.tap(find.text('شاي'));
    await t.pump();
    await t.tap(find.text('مراجعة الطلب'));
    await t.pumpAndSettle();
    expect(find.text('الطلب الحالي'), findsOneWidget);
    expect(find.textContaining('30 ج'), findsWidgets);
    await t.tap(find.byTooltip('تقليل'));
    await t.pumpAndSettle();
    expect(find.textContaining('15 ج  ×  1'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('without the recipes module the product editor is locked and materials still work', (t) async {
    t.view.physicalSize = const Size(420, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = DemoRepo(loginAs: 'cafe@example.com');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: CatalogAdmin(repo: repo, tenantId: 't1', hasInventory: true, hasRecipes: false))));
    await t.pumpAndSettle();
    expect(find.textContaining('مكوّنات'), findsNothing);
    await t.tap(find.text('لاتيه'));
    await t.pumpAndSettle();
    expect(find.text('الوصفات غير متاحة في باقتك الحالية'), findsOneWidget);
    expect(find.text('إضافة مكوّن'), findsNothing);
    await t.tap(find.byType(CloseButton));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('المواد الخام'));
    await t.pumpAndSettle();
    expect(find.text('بن'), findsOneWidget);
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
