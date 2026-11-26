import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/screens/restaurant_pack.dart';

void main() {
  test('menu engineering classes', () {
    final star = {'qty': 10, 'margin': 100};
    final dog = {'qty': 1, 'margin': 1};
    expect(MenuEngineeringPage.klass(star, 5, 5), 'نجم');
    expect(MenuEngineeringPage.klass(dog, 5, 5), 'ضعيف');
    expect(MenuEngineeringPage.klass({'qty': 10, 'margin': 10}, 5, 5), 'شغّال');
    expect(MenuEngineeringPage.klass({'qty': 1, 'margin': 100}, 5, 5), 'محتاج دفعة');
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('restaurant pages fit at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo();
      for (final page in <Widget>[ReservationsPage(repo: r, tenantId: 't'), ReadyBoardPage(repo: r, tenantId: 't'), MenuEngineeringPage(repo: r, tenantId: 't')]) {
        await t.pumpWidget(MaterialApp(locale: const Locale('ar'), home: Directionality(textDirection: TextDirection.rtl, child: Features(off: const {}, child: page))));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    });
  }
}
