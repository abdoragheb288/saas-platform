import '../data/repo.dart';

/// Costing rules, kept free of UI so they can be unit tested.
/// Costs are per base unit (g, ml or piece). The server holds the real numbers;
/// this mirrors its math for previews and for product cost shown from the recipe.

/// Cost per base unit entered as price per kg / litre / piece.
num unitCostFromDisplay(String unit, num displayPrice) => unit == 'piece' ? displayPrice : displayPrice / 1000;

/// Price per kg / litre / piece for a base-unit cost.
num displayCost(String unit, num unitCost) => unit == 'piece' ? unitCost : unitCost * 1000;

String displayCostUnit(String unit) => unit == 'g' ? 'كجم' : unit == 'ml' ? 'لتر' : 'قطعة';

/// Moving weighted average after receiving [qty] for [lineTotal].
/// With no known cost, or no stock on hand, the new price is the cost.
num weightedAvg({required num stock, required num? oldAvg, required num qty, required num lineTotal}) {
  if (qty <= 0) throw ArgumentError('qty');
  if (oldAvg == null || stock <= 0) return lineTotal / qty;
  return (stock * oldAvg + lineTotal) / (stock + qty);
}

class ProductCost {
  const ProductCost(this.cost, this.complete, this.hasRecipe);
  final num cost;
  /// False when any ingredient has no cost yet.
  final bool complete;
  final bool hasRecipe;
}

ProductCost productCost(String menuItemId, List<Rec> recipes, Map<String, num> costs) {
  var total = 0.0, complete = true, any = false;
  for (final r in recipes) {
    if (r['menu_item_id'] != menuItemId) continue;
    any = true;
    final c = costs[r['raw_material_id']];
    if (c == null) { complete = false; continue; }
    total += c * (r['qty'] as num);
  }
  return ProductCost(total, complete, any);
}

/// Gross margin in percent, or null when the price is zero.
num? marginPct(num price, num cost) => price <= 0 ? null : (price - cost) / price * 100;

String pctText(num p) => '${p.round()}%';

/// Profit figures of the daily report. Only orders with a complete cost count.
class ProfitView {
  const ProfitView(this.revenue, this.cost, this.costed, this.uncosted);
  final num revenue, cost;
  final int costed, uncosted;
  num get profit => revenue - cost;
  num? get margin => revenue <= 0 ? null : profit / revenue * 100;
}

/// Null when the report carries no cost data (not owner/manager, or older server).
ProfitView? profitOf(Rec report) {
  if (!report.containsKey('cost')) return null;
  return ProfitView(report['costed_revenue'] as num, report['cost'] as num, (report['costed_count'] as num).toInt(), (report['uncosted_count'] as num).toInt());
}
