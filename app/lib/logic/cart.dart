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

  bool get isEmpty => _qty.isEmpty;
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

  /// Drops lines whose menu item is no longer available (deleted or switched off).
  void retainOnly(Set<String> available) => _qty.removeWhere((id, _) => !available.contains(id));

  num total(Map<String, num> priceById) =>
      _qty.entries.fold<num>(0, (sum, e) => sum + (priceById[e.key] ?? 0) * e.value);

  List<Map<String, dynamic>> toLines() =>
      [for (final e in _qty.entries) {'menu_item_id': itemOf(e.key), 'qty': e.value, if (variantOf(e.key) != null) 'variant_id': variantOf(e.key)}];

  /// A cart line is keyed by the menu item id, or "itemId|variantId" for a size/flavour.
  static String lineKey(String itemId, [String? variantId]) => variantId == null ? itemId : '$itemId|$variantId';
  static String itemOf(String key) => key.split('|').first;
  static String? variantOf(String key) => key.contains('|') ? key.split('|')[1] : null;

  /// Total pieces of one menu item across all its variants.
  int qtyOfItem(String itemId) => _qty.entries.where((e) => itemOf(e.key) == itemId).fold(0, (a, e) => a + e.value);
  /// The most recently added variant line of an item that is still in the cart (used by the tile minus button).
  String? lastKeyOfItem(String itemId) {
    String? k;
    for (final e in _qty.keys) { if (itemOf(e) == itemId) k = e; }
    return k;
  }
}
