import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/data/demo_repo.dart';
import 'package:platform_app/features.dart';
import 'package:platform_app/screens/clothing_pack.dart';

void main() {
  for (final w in [320.0, 390.0]) {
    testWidgets('seasons page fits at ${w.toInt()} px and opens the item sheet', (t) async {
      t.view.physicalSize = Size(w, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = DemoRepo();
      await t.pumpWidget(MaterialApp(locale: const Locale('ar'), home: Directionality(textDirection: TextDirection.rtl, child: Features(off: const {}, child: SeasonsPage(repo: r, tenantId: 't')))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('من غير موسم'), findsOneWidget);
      await t.tap(find.byType(ListTile).first);
      await t.pumpAndSettle();
      expect(find.text('احفظ الموسم'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'صيف');
      await t.tap(find.text('احفظ الموسم'));
      await t.pumpAndSettle();
      expect(find.text('صيف'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
