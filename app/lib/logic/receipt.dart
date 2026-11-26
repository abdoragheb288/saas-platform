import '../data/repo.dart';
import 'cart.dart';

/// Plain-text receipt built only from numbers stored on the order (never recomputed from current prices).
/// [business] is the shop name. Lines: items, subtotal, discount, other charges (tax or fees, the stored gap), total.
String receiptText(Rec order, {String business = ''}) {
  final items = ((order['order_items'] as List?) ?? const []).cast<Map>();
  final sub = items.fold<num>(0, (a, i) => a + (i['qty'] as num) * (i['unit_price'] as num));
  final disc = (order['discount_amount'] as num?) ?? 0;
  final total = order['total'] as num;
  final other = total - (sub - disc);
  final b = StringBuffer();
  if (business.trim().isNotEmpty) b.writeln(business.trim());
  b.writeln('إيصال طلب رقم ${order['number']}');
  final at = order['created_at'];
  if (at is String && at.length >= 10) b.writeln(at.substring(0, 10));
  final table = order['table_label'];
  if (table is String && table.isNotEmpty) b.writeln('طاولة $table');
  b.writeln('--------------');
  for (final i in items) {
    final q = i['qty'] as num, p = i['unit_price'] as num;
    // isolates keep a Latin item name from reordering the digits and the currency sign in right-to-left text
    b.writeln('\u2068${i['name']} × ${q % 1 == 0 ? q.toInt() : q}\u2069  \u2068${money(q * p)} ج\u2069');
  }
  b.writeln('--------------');
  b.writeln('المجموع: ${money(sub)} ج');
  if (disc > 0) b.writeln('خصم: -${money(disc)} ج');
  if (other.abs() >= 0.005) b.writeln('${other > 0 ? 'ضريبة ورسوم' : 'تسوية'}: ${money(other.abs())} ج');
  b.writeln('الإجمالي: ${money(total)} ج');
  final m = order['payment_method'];
  if (order['paid_at'] != null && m is String) b.writeln('الدفع: ${m == 'cash' ? 'نقدًا' : m == 'card' ? 'بطاقة' : m == 'split' ? 'مقسّم' : m == 'credit' ? 'رصيد' : m}');
  b.writeln('شكرًا لزيارتكم');
  return b.toString();
}

/// Kitchen ticket as plain text (no prices): order number, table, time, lines with add-ons, note. Copy it or paste it into any printer app.
String kitchenTicketText(Rec order) {
  final fired = (order['fired_courses'] as num?) ?? 1;
  // held courses stay off the ticket until the cashier fires them
  final items = ((order['order_items'] as List?) ?? const []).cast<Map>().where((i) => ((i['course'] as num?) ?? 1) <= fired).toList();
  final b = StringBuffer();
  b.writeln('تذكرة مطبخ - طلب رقم ${order['number']}');
  final table = order['table_label'];
  if (table is String && table.isNotEmpty) b.writeln('طاولة $table');
  final at = order['created_at'];
  if (at is String && at.length >= 16) b.writeln(at.substring(11, 16));
  b.writeln('--------------');
  for (final i in items) {
    final q = i['qty'] as num;
    b.writeln('${q % 1 == 0 ? q.toInt() : q} × ${i['name']}');
  }
  final note = order['note'];
  if (note is String && note.trim().isNotEmpty) {
    b.writeln('--------------');
    b.writeln('ملاحظة: ${note.trim()}');
  }
  return b.toString();
}
