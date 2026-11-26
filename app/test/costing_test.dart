import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/logic/costing.dart';

void main() {
  test('weighted average cost', () {
    expect(weightedAvg(stock: 0, oldAvg: null, qty: 1000, lineTotal: 600), closeTo(0.6, 1e-9));
    expect(weightedAvg(stock: 1000, oldAvg: 0.6, qty: 1000, lineTotal: 800), closeTo(0.7, 1e-9));
    expect(weightedAvg(stock: 0, oldAvg: 0.6, qty: 500, lineTotal: 500), closeTo(1.0, 1e-9));
    expect(weightedAvg(stock: 300, oldAvg: null, qty: 100, lineTotal: 40), closeTo(0.4, 1e-9));
    expect(() => weightedAvg(stock: 1, oldAvg: 1, qty: 0, lineTotal: 1), throwsArgumentError);
  });

  test('display and base unit conversion', () {
    expect(unitCostFromDisplay('g', 600), 0.6);
    expect(displayCost('ml', 0.04), closeTo(40, 1e-9));
    expect(unitCostFromDisplay('piece', 3), 3);
    expect(displayCostUnit('g'), 'كجم');
  });

  test('product cost from the recipe, with a missing ingredient cost', () {
    final recipes = [
      {'menu_item_id': 'a', 'raw_material_id': 'm1', 'qty': 18},
      {'menu_item_id': 'a', 'raw_material_id': 'm2', 'qty': 200},
      {'menu_item_id': 'b', 'raw_material_id': 'm3', 'qty': 80},
    ];
    final p = productCost('a', recipes, {'m1': 0.6, 'm2': 0.04});
    expect(p.complete, true);
    expect(p.cost, closeTo(18.8, 1e-9));
    expect(marginPct(45.5, p.cost)!.round(), 59);
    final q = productCost('a', recipes, {'m1': 0.6});
    expect(q.complete, false);
    expect(productCost('zzz', recipes, {}).hasRecipe, false);
    expect(marginPct(0, 5), isNull);
  });

  test('profit view only from owner data and only costed orders', () {
    expect(profitOf({'revenue': 10}), isNull);
    final v = profitOf({'cost': 40, 'costed_revenue': 100, 'costed_count': 2, 'uncosted_count': 1})!;
    expect(v.profit, 60);
    expect(v.margin, 60);
    expect(v.uncosted, 1);
  });
}
