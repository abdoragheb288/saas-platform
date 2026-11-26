/// Order cart rules, kept free of UI so they can be unit tested.
/// The server recomputes every price and total; this is only the on-screen preview.
const maxQtyPerLine = 99;
const maxLines = 50;

String money(num n) {
  final r = (n * 100).round() / 100;
  return r == r.truncate() ? r.toInt().toString() : r.toStringAsFixed(2);
}

class Cart {
  final Map<String, int> _qty = {};
  /// Price of each add-on (modifier id), refreshed by the screen; only used for the on-screen preview.
  Map<String, num> modPrice = const {};

  bool get isEmpty => _qty.isEmpty;
  Iterable<String> get keys => _qty.keys;
  int get lineCount => _qty.length;
  int qtyOf(String id) => _qty[id] ?? 0;
  int get itemCount => _qty.values.fold(0, (a, b) => a + b);

  /// Returns false when a limit stops the change.
  bool add(String id) {
    final q = qtyOf(id);
    if (q >= maxQtyPerLine) return false;
    if (q == 0 && _qty.length >= maxLines) return false;
    _qty[id] = q + 1;
    return true;
  }

  void remove(String id) {
    final q = qtyOf(id);
    if (q <= 1) {
      _qty.remove(id);
    } else {
      _qty[id] = q - 1;
    }
  }

  void clear() => _qty.clear();

  /// For holding a cart: the lines as plain data, and the way back. Restoring adds to what is there, within the limits.
  List<Map<String, dynamic>> snapshot() => [for (final e in _qty.entries) {'k': e.key, 'qty': e.value}];
  void restore(List<dynamic> lines) {
    for (final l in lines) {
      final m = l as Map;
      final k = '${m['k']}';
      final q = (m['qty'] as num).toInt();
      for (var i = 0; i < q; i++) { if (!add(k)) break; }
    }
  }

  /// Drops lines whose menu item is no longer available (deleted or switched off).
  /// A line with add-ons stays while its base line (item or item|variant) is available and every add-on still exists.
  void retainOnly(Set<String> available) => _qty.removeWhere((id, _) => !available.contains(baseKey(id)) || modsOf(id).any((m) => !modPrice.containsKey(m)));

  num priceOf(String key, Map<String, num> priceById) =>
      priceById[key] ?? ((priceById[baseKey(key)] ?? 0) + modsOf(key).fold<num>(0, (a, m) => a + (modPrice[m] ?? 0)));

  num total(Map<String, num> priceById) =>
      _qty.entries.fold<num>(0, (sum, e) => sum + priceOf(e.key, priceById) * e.value);

  List<Map<String, dynamic>> toLines() =>
      [for (final e in _qty.entries) {'menu_item_id': itemOf(e.key), 'qty': e.value, if (variantOf(e.key) != null) 'variant_id': variantOf(e.key), if (modsOf(e.key).isNotEmpty) 'modifier_ids': modsOf(e.key)}];

  /// A cart line is keyed by the menu item id, "itemId|variantId" for a size/flavour, and "...|m1,m2" when add-ons are chosen.
  static String lineKey(String itemId, [String? variantId, List<String> mods = const []]) {
    if (mods.isEmpty) return variantId == null ? itemId : '$itemId|$variantId';
    final sorted = [...mods]..sort();
    return '$itemId|${variantId ?? ''}|${sorted.join(',')}';
  }
  static String itemOf(String key) => key.split('|').first;
  static String? variantOf(String key) {
    final p = key.split('|');
    return p.length > 1 && p[1].isNotEmpty ? p[1] : null;
  }
  static List<String> modsOf(String key) {
    final p = key.split('|');
    return p.length > 2 && p[2].isNotEmpty ? p[2].split(',') : const [];
  }
  static String baseKey(String key) => lineKey(itemOf(key), variantOf(key));

  /// Total pieces of one menu item across all its variants.
  int qtyOfItem(String itemId) => _qty.entries.where((e) => itemOf(e.key) == itemId).fold(0, (a, e) => a + e.value);
  /// The most recently added variant line of an item that is still in the cart (used by the tile minus button).
  String? lastKeyOfItem(String itemId) {
    String? k;
    for (final e in _qty.keys) { if (itemOf(e) == itemId) k = e; }
    return k;
  }
}
