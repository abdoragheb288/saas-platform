import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/logic/catalog.dart';

void main() {
  final cats = [
    {'id': 'c1', 'name': 'ساخن'},
    {'id': 'c2', 'name': 'مخبوزات'},
  ];
  final menu = [
    {'id': 'a', 'name': 'لاتيه', 'category_id': 'c1', 'active': true},
    {'id': 'b', 'name': 'كرواسون', 'category_id': 'c2', 'active': true},
    {'id': 'c', 'name': 'ماء', 'category_id': null, 'active': true},
    {'id': 'd', 'name': 'قديم', 'category_id': 'gone', 'active': false},
  ];
  test('sections follow category order, uncategorised last, deleted category falls back', () {
    final s = buildSections(menu, cats);
    expect(s.map((x) => x.title), ['ساخن', 'مخبوزات', 'أخرى']);
    expect(s.last.items.map((m) => m['id']), ['c', 'd']);
    expect(buildSections(menu, cats, categoryId: 'c2').single.items.single['id'], 'b');
    expect(buildSections(menu, cats, categoryId: uncategorisedId).single.items.length, 2);
    expect(buildSections(menu, cats, onlyActive: true).last.items.single['id'], 'c');
  });
  test('without categories everything is one section', () {
    expect(buildSections(menu, []).single.title, 'المنتجات');
  });
  test('search ignores alef, yeh and heh variants and diacritics', () {
    expect(buildSections([{'id': 'x', 'name': 'قهوة تركي', 'category_id': null}], [], query: 'قهوه').length, 1);
    expect(buildSections([{'id': 'x', 'name': 'إسبريسو', 'category_id': null}], [], query: 'اسبريسو').length, 1);
    expect(buildSections(menu, cats, query: 'لاتي').single.items.single['id'], 'a');
    expect(buildSections(menu, cats, query: 'zzz'), isEmpty);
  });
  test('quantity and stock text', () {
    expect(qtyText(2), '2');
    expect(qtyText(2.5), '2.5');
    expect(qtyText(0.125), '0.125');
    expect(stockText(2500, 'g'), '2.5 كجم');
    expect(stockText(900, 'g'), '900 جرام');
    expect(stockText(-80, 'g'), '-80 جرام');
    expect(stockText(12, 'piece'), '12 قطعة');
  });
  test('shortage and low stock', () {
    final mats = {'r': {'id': 'r', 'stock': 0, 'min_stock': 5, 'active': true}};
    final rec = [{'menu_item_id': 'a', 'raw_material_id': 'r', 'qty': 1}];
    expect(hasShortage('a', rec, mats), true);
    expect(hasShortage('b', rec, mats), false);
    expect(isLow({'stock': 5, 'min_stock': 5, 'active': true}), true);
    expect(isLow({'stock': 6, 'min_stock': 5, 'active': true}), false);
    expect(isLow({'stock': 0, 'min_stock': 5, 'active': false}), false);
  });
}
