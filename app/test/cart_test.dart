import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/logic/cart.dart';

void main() {
  test('add, remove and total', () {
    final c = Cart();
    expect(c.isEmpty, true);
    c.add('a'); c.add('a'); c.add('b');
    expect(c.qtyOf('a'), 2);
    expect(c.itemCount, 3);
    expect(c.total({'a': 45.5, 'b': 30}), 121);
    c.remove('a'); c.remove('a'); c.remove('a');
    expect(c.qtyOf('a'), 0);
    expect(c.lineCount, 1);
  });
  test('limits', () {
    final c = Cart();
    for (var i = 0; i < maxQtyPerLine; i++) { expect(c.add('a'), true); }
    expect(c.add('a'), false);
    final d = Cart();
    for (var i = 0; i < maxLines; i++) { expect(d.add('i$i'), true); }
    expect(d.add('extra'), false);
    expect(d.add('i0'), true);
  });
  test('lines for the server carry ids and quantities only', () {
    final c = Cart()..add('a')..add('a');
    expect(c.toLines(), [{'menu_item_id': 'a', 'qty': 2}]);
  });
  test('unavailable items are dropped', () {
    final c = Cart()..add('a')..add('b');
    c.retainOnly({'b'});
    expect(c.qtyOf('a'), 0);
    expect(c.qtyOf('b'), 1);
  });
  test('money formatting', () {
    expect(money(121), '121');
    expect(money(136.5), '136.50');
    expect(money(0.1 + 0.2), '0.30');
  });
  test('variant lines are separate and sent with variant_id', () {
    final c = Cart();
    final a = Cart.lineKey('m1', 'v1'), b = Cart.lineKey('m1', 'v2');
    c.add(a); c.add(a); c.add(b); c.add('m2');
    expect(c.qtyOfItem('m1'), 3);
    expect(c.lineCount, 3);
    expect(c.total({a: 20, b: 30, 'm2': 5}), 75);
    expect(c.lastKeyOfItem('m1'), b);
    final lines = c.toLines();
    expect(lines.firstWhere((l) => l['variant_id'] == 'v1')['qty'], 2);
    expect(lines.firstWhere((l) => l['menu_item_id'] == 'm2').containsKey('variant_id'), false);
    c.retainOnly({'m2', a});
    expect(c.lineCount, 2);
  });
}
