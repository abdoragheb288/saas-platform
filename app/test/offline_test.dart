import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/data/offline_store.dart';
import 'package:platform_app/logic/offline_queue.dart';
import 'package:platform_app/screens/offline_banner.dart';
import 'package:platform_app/theme.dart';

void main() {
  test('queue: kept while offline, sent once when back, replay makes no second order', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    final q = OfflineQueue(MemoryOfflineStore());
    q.add(t, 'k-off-1', null, 'x', [{'menu_item_id': item['id'], 'qty': 1}]);
    q.add(t, 'k-off-1', null, 'x', [{'menu_item_id': item['id'], 'qty': 1}]);
    expect(q.all().length, 1);
    r.offline = true;
    var res = await q.flush(r, t);
    expect([res['sent'], res['failed']], [0, 0]);
    expect(q.all().length, 1);
    r.offline = false;
    final before = (await r.openOrders(t)).length;
    res = await q.flush(r, t);
    expect(res['sent'], 1);
    expect(q.all(), isEmpty);
    expect((await r.openOrders(t)).length, before + 1);
    // the same order arriving again (a lost reply) is a no-op
    final again = await r.replayOffline(t, null, 'x', [{'menu_item_id': item['id'], 'qty': 1}], 'k-off-1', DateTime.now());
    expect(again['repeat'], true);
    expect((await r.openOrders(t)).length, before + 1);
  });

  test('queue: a refused order stays and is counted, later ones still go', () async {
    final r = DemoRepo(loginAs: 'cafe@example.com');
    const t = 't1';
    final item = (await r.menu(t)).firstWhere((m) => m['active'] == true);
    final q = OfflineQueue(MemoryOfflineStore());
    q.add(t, 'bad', null, null, [{'menu_item_id': 'gone', 'qty': 1}]);
    q.add(t, 'good', null, null, [{'menu_item_id': item['id'], 'qty': 1}]);
    final res = await q.flush(r, t);
    expect([res['sent'], res['failed']], [1, 1]);
    expect(q.all().map((e) => e['key']), ['bad']);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('banner at ${w.toInt()} px shows the count and sends', (tester) async {
      tester.view.physicalSize = Size(w, 700); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final r = DemoRepo(loginAs: 'cafe@example.com');
      final item = (await r.menu('t1')).firstWhere((m) => m['active'] == true);
      final q = OfflineQueue(MemoryOfflineStore());
      r.offline = true;
      q.add('t1', 'kb1', null, null, [{'menu_item_id': item['id'], 'qty': 1}]);
      q.add('t1', 'kb2', null, null, [{'menu_item_id': item['id'], 'qty': 1}]);
      await tester.pumpWidget(MaterialApp(theme: Ds.theme(), builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!), home: Scaffold(body: OfflineBanner(repo: r, tenantId: 't1', queue: q))));
      await tester.pump();
      await tester.pump();
      expect(find.text('2 طلب مستني الإرسال من الجهاز ده'), findsOneWidget);
      expect(tester.takeException(), isNull);
      r.offline = false;
      await tester.tap(find.text('ابعت دلوقتي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(q.all(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
