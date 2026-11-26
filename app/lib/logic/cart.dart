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
      [for (final e in _qty.entries) {'menu_item_id': e.key, 'qty': e.value}];
}
