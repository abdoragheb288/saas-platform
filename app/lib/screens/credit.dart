import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import '../logic/cart.dart';
import 'common.dart';

/// Add money to a customer's balance or to a gift card. The money is taken outside the app (cash or card machine).
Future<bool> topUpCredit(BuildContext c, Repo repo, String tenantId, {String? customerId, String? customerName}) async {
  final gift = customerId == null;
  final amt = TextEditingController(), code = TextEditingController(), label = TextEditingController();
  var method = 'cash';
  final ok = await showDialog<bool>(
    context: c,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text(gift ? 'كارت هدية جديد' : 'شحن رصيد ${customerName ?? ''}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (gift) ...[
          TextField(controller: code, maxLength: 40, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'كود الكارت (4 حروف أو أكتر)', counterText: '')),
          TextField(controller: label, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم الكارت أو صاحبه', counterText: '')),
        ],
        TextField(controller: amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المبلغ بالجنيه')),
        const SizedBox(height: 10),
        const Text('اتحصّل إزاي؟', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, children: [
          ChoiceChip(label: const Text('نقدًا'), selected: method == 'cash', onSelected: (_) => set(() => method = 'cash')),
          ChoiceChip(label: const Text('بطاقة'), selected: method == 'card', onSelected: (_) => set(() => method = 'card')),
        ]),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تسجيل الشحن')),
      ],
    )),
  );
  final v = num.tryParse(amt.text.trim());
  if (ok != true || !c.mounted) return false;
  if (v == null || v <= 0) { toast(c, 'اكتب مبلغ صحيح'); return false; }
  if (gift && code.text.trim().length < 4) { toast(c, 'كود الكارت لازم 4 حروف على الأقل'); return false; }
  var done = false;
  await guarded(c, () async {
    await repo.issueCredit(tenantId, gift ? 'gift_card' : 'customer', customerId, gift ? code.text.trim() : null, gift ? (label.text.trim().isEmpty ? 'كارت هدية' : label.text.trim()) : null, v, method);
    done = true;
  }, () { if (c.mounted) toast(c, 'تم تسجيل الشحن'); });
  return done;
}

/// Cashier: pay the amount due from a customer's balance or a gift card; any rest is taken in cash.
Future<bool> payWithCredit(BuildContext c, Repo repo, String tenantId, Rec o) async {
  final due = ((o['due'] ?? o['total']) as num);
  final code = TextEditingController();
  Rec? acc;
  String? err;
  final customerId = o['customer_id'] as String?;
  final ok = await showModalBottomSheet<bool>(
    context: c, isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Future<void> look({required bool byCustomer}) async {
        try {
          final r = await repo.creditBalance(tenantId, byCustomer ? customerId : null, byCustomer ? null : code.text.trim());
          set(() { acc = r['account'] == null ? null : r; err = r['account'] == null ? 'مفيش رصيد بالكود ده' : null; });
        } catch (e) { set(() { acc = null; err = e is String ? e : 'تعذر التحقق'; }); }
      }
      final bal = acc == null ? 0 : (acc!['balance'] as num);
      final use = bal < due ? bal : due;
      return SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الدفع بالرصيد: ${money(due)} ج', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('الطلب رقم ${o['number']}', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
          const SizedBox(height: 12),
          if (customerId != null) OutlinedButton.icon(onPressed: () => look(byCustomer: true), icon: const Icon(Icons.person_outline), label: const Text('رصيد العميل المربوط بالطلب')),
          if (customerId != null) const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: code, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'كود كارت الهدية'))),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: () => look(byCustomer: false), child: const Text('تحقق')),
          ]),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: Ds.danger))),
          if (acc != null) Container(
            margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              Text('${acc!['name'] ?? 'الرصيد'}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('الرصيد ${money(bal)} ج', style: const TextStyle(color: Ds.muted)),
              const SizedBox(height: 6),
              Text(bal <= 0 ? 'الرصيد فاضي' : use >= due ? 'هيتخصم ${money(use)} ج بالكامل' : 'هيتخصم ${money(use)} ج والباقي ${money(due - use)} ج نقدًا', style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(height: 16),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Ds.success), onPressed: acc != null && bal > 0 ? () => Navigator.pop(ctx, true) : null, child: const Text('تأكيد الدفع بالرصيد')),
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
        ]),
      ));
    }),
  );
  if (ok != true || acc == null || !c.mounted) return false;
  final bal = acc!['balance'] as num;
  final use = bal < due ? bal : due;
  var done = false;
  await guarded(c, () async {
    await repo.paySplit(o['id'] as String, [
      {'method': 'credit', 'account_id': acc!['account'], 'amount': use},
      if (use < due) {'method': 'cash', 'amount': due - use},
    ]);
    done = true;
  });
  return done;
}

/// Report block: money loaded and spent as credit, and the balance still owed to customers.
class CreditBlock extends StatelessWidget {
  const CreditBlock({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  Widget build(BuildContext context) => FutureBuilder<Rec>(
        future: repo.reportCredit(tenantId),
        builder: (c, s) {
          if (!s.hasData) return const SizedBox.shrink();
          final v = s.data!;
          Widget row(String l, num x, {Color? col}) => Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [Expanded(child: Text(l, style: const TextStyle(color: Ds.muted))), Text('${money(x)} ج', style: TextStyle(fontWeight: FontWeight.w700, color: col ?? Ds.ink))]));
          final topup = (v['topup_cash'] as num) + (v['topup_card'] as num);
          if (topup == 0 && (v['credit_used'] as num) == 0 && (v['outstanding'] as num) == 0) return const SizedBox.shrink();
          return Container(
            margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('الرصيد وكروت الهدايا', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              row('شحن اليوم (نقدًا + بطاقة)', topup),
              row('مدفوع بالرصيد', v['credit_used'] as num),
              row('مرتجع للرصيد', v['credit_refunded'] as num),
              const Divider(height: 22),
              row('رصيد العملاء المتبقي (التزام)', v['outstanding'] as num),
            ]),
          );
        },
      );
}
