import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/data/receipt_out.dart';
import 'package:platform_app/logic/receipt.dart';

void main() {
  test('receipt uses stored numbers: discount and extra charge lines', () {
    final t = receiptText({
      'number': 12, 'created_at': '2026-11-26T10:00:00Z', 'table_label': '4', 'total': 207.0, 'discount_amount': 20, 'payment_method': 'cash', 'paid_at': '2026-11-26T10:05:00Z',
      'order_items': [{'name': 'لاتيه', 'qty': 2, 'unit_price': 100}, {'name': 'كوكيز', 'qty': 1, 'unit_price': 20}],
    }, business: 'كافيه');
    expect(t, contains('إيصال طلب رقم 12'));
    expect(t, contains('لاتيه × 2'));
    expect(t, contains('خصم: -'));
    expect(t, contains('ضريبة ورسوم'));
    expect(t, contains('الدفع: نقدًا'));
  });
  test('no discount and exact total: no extra lines', () {
    final t = receiptText({'number': 1, 'total': 50, 'order_items': [{'name': 'شاي', 'qty': 1, 'unit_price': 50}]});
    expect(t.contains('خصم'), false);
    expect(t.contains('ضريبة'), false);
    expect(t.contains('الدفع'), false);
  });

  test('print page: 80 mm, RTL, text escaped', () {
    final h = receiptHtml('قهوة <b>x</b> & شاي');
    expect(h.contains('size:80mm'), true);
    expect(h.contains('dir="rtl"'), true);
    expect(h.contains('&lt;b&gt;x&lt;/b&gt; &amp; شاي'), true);
    expect(h.contains('<b>x</b>'), false);
  });
}
