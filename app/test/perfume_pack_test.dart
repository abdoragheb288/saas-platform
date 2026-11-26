import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/screens/perfume_pack.dart';

void main() {
  test('demo attributes: set, trim, remove', () async {
    final r = DemoRepo();
    await r.setItemAttribute('i', ' عائلة ', ' شرقي ');
    expect((await r.itemAttributes('t', 'i')).single, {'key': 'عائلة', 'value': 'شرقي'});
    await r.setItemAttribute('i', 'عائلة', '');
    expect(await r.itemAttributes('t', 'i'), isEmpty);
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('decant page fits at ${w.toInt()} px', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(locale: const Locale('ar'), home: Directionality(textDirection: TextDirection.rtl, child: Features(off: const {}, child: DecantPage(repo: DemoRepo(), tenantId: 't')))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
