import '../data/repo.dart';

/// Pure catalogue rules (grouping, search, stock text), kept free of UI so they can be unit tested.

const uncategorisedId = '_none';

const unitNames = {'g': 'جرام', 'ml': 'مللي', 'piece': 'قطعة'};

/// 2 -> "2", 2.5 -> "2.5", 2.125 -> "2.125". At most 3 decimals, no trailing zeros.
String qtyText(num n) {
  final r = (n * 1000).round() / 1000;
  if (r == r.truncate()) return r.truncate().toString();
  return r.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
}

/// Stock with its unit; big gram / millilitre amounts read as kg / litre.
String stockText(num n, String unit) {
  final a = n.abs();
  if (unit == 'g' && a >= 1000) return '${qtyText(n / 1000)} كجم';
  if (unit == 'ml' && a >= 1000) return '${qtyText(n / 1000)} لتر';
  return '${qtyText(n)} ${unitNames[unit] ?? unit}';
}

/// Arabic-friendly search form: no diacritics, alef/yeh/heh variants unified, lower case.
String normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .trim();

class Section {
  const Section(this.id, this.title, this.items);
  final String id;
  final String title;
  final List<Rec> items;
}

/// Products grouped by category, in category order, uncategorised last.
/// [categoryId] null shows every category, [uncategorisedId] only products without one.
/// [query] filters by product name. Empty sections are dropped.
List<Section> buildSections(List<Rec> menu, List<Rec> cats, {String? categoryId, String query = '', bool onlyActive = false}) {
  final q = normalize(query);
  bool match(Rec m) => (!onlyActive || m['active'] == true) && (q.isEmpty || normalize('${m['name']}').contains(q));
  final known = {for (final c in cats) c['id'] as String};
  final out = <Section>[];
  for (final c in cats) {
    final id = c['id'] as String;
    if (categoryId != null && categoryId != id) continue;
    final items = menu.where((m) => m['category_id'] == id && match(m)).toList();
    if (items.isNotEmpty) out.add(Section(id, '${c['name']}', items));
  }
  if (categoryId == null || categoryId == uncategorisedId) {
    final items = menu.where((m) => !known.contains(m['category_id']) && match(m)).toList();
    if (items.isNotEmpty) out.add(Section(uncategorisedId, cats.isEmpty ? 'المنتجات' : 'أخرى', items));
  }
  return out;
}

/// True when a recipe ingredient of [menuItemId] is at or below zero stock.
bool hasShortage(String menuItemId, List<Rec> recipes, Map<String, Rec> materialsById) {
  for (final r in recipes) {
    if (r['menu_item_id'] != menuItemId) continue;
    final m = materialsById[r['raw_material_id']];
    if (m != null && (m['stock'] as num) <= 0) return true;
  }
  return false;
}

bool isLow(Rec m) => m['active'] == true && (m['stock'] as num) <= (m['min_stock'] as num);
