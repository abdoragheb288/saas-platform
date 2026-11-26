import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/logic/payment.dart';

void main() {
  test('discount and due', () {
    expect(discountFor(100, 10), 10);
    expect(discountFor(33.33, 15), 5);
    expect(amountDue(100, 20), 80);
    expect(amountDue(100, 0, taxRate: 14, taxInclusive: false), 114);
    expect(amountDue(100, 0, taxRate: 14, taxInclusive: true), 100);
  });
  test('split needs cash strictly between 0 and due', () {
    expect(splitOf(90, 50)!.card, 40);
    expect(splitOf(90, 0), isNull);
    expect(splitOf(90, 90), isNull);
    expect(splitOf(90, null), isNull);
  });
  test('drawer difference', () {
    expect(drawerDifference(500, 490), -10);
    expect(drawerDifference(500, 500), 0);
  });
}
